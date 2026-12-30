import Carbon.HIToolbox
import Cocoa
import Combine
import SwiftUI

final class QuickWindow: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  var handle: ((NSEvent) -> Bool)?
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, attachedSheet == nil, handle?(event) == true { return }
    super.sendEvent(event)
  }
}

@MainActor final class Driver: NSObject, NSApplicationDelegate, NSMenuDelegate {
  static var file: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("QuickPaste-Glass/favorites.plist")
  }
  var shelf: Shelf
  var instance: InstanceLock?
  var loading = false
  var terminationSignal: DispatchSourceSignal?
  var feedbackID = UUID()
  let conversion = DispatchQueue(label: "local.quickpaste.glass.convert", qos: .userInitiated)
  var generation = 0
  private(set) var pendingInputs = 0
  private var waitingTIFF: (stamp: Int, order: UInt64, copiedAt: Date)?
  init(shelf: Shelf, instance: InstanceLock? = nil) {
    self.shelf = shelf
    self.instance = instance
    super.init()
  }
  private func startLive() {
    DispatchQueue.global(qos: .utility).async { ScreenshotDrag.resumeCleanup() }
    loading = true
    let file = shelf.file
    Favorites.io.async { [weak self] in
      let records = try? Favorites.read(file)
      DispatchQueue.main.async {
        guard let self else { return }
        self.shelf.load(records)
        self.loading = false
        self.install()
      }
    }
  }
  let detail = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  let settings = UserDefaults.standard
  var subscriptions = Set<AnyCancellable>()
  var authCheck: Timer?
  var targetWasPi = false
  var noticeID = UUID()
  var lastStatus = ""
  // macOS 27.3 can grant access to just the destination. These checks never prompt.
  func allowsTarget(_ bundle: String) -> Bool {
    guard !bundle.isEmpty else { return false }
    if #available(macOS 27.3, *) {
      let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
      return AXIsProcessTrustedWithOptions([key: bundle] as CFDictionary)
    }
    return AXIsProcessTrusted()
  }
  var globalAccess: Bool {
    if #available(macOS 27.3, *) {
      let key = kAXTrustedCheckOptionTargetBundleIdentifier as String
      return AXIsProcessTrustedWithOptions(
        [key: kAXTrustedCheckTargetAllApplications] as CFDictionary)
    }
    return AXIsProcessTrusted()
  }
  func publish() {
    guard !shelf.sample else { return }
    let trusted = AXIsProcessTrusted()
    let state = [
      "recording": !shelf.paused, "hotkey": shortcut != nil, "permission": trusted,
      "direct": auto && trusted, "pi": pi && auto && allowsTarget("com.mitchellh.ghostty"),
      "global": globalAccess,
    ]
    let value = state.keys.sorted().map { $0 + "=" + String(state[$0]!) }.joined(separator: ",")
    guard lastStatus != value else { return }
    lastStatus = value
    settings.set(value, forKey: "RuntimeStatus")
    settings.set(Int(getpid()), forKey: "RuntimePID")
    bar?.button?.toolTip =
      "OhMyClipboard · " + (shelf.paused ? "已暂停" : "记录中") + (shortcut == nil ? "" : " · ⌃⌘V")
      + (auto && trusted ? " · 单击粘贴" : " · 仅复制")
  }
  func requestDirect() {
    auto = true
    settings.set(true, forKey: "Direct")
    let ok = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    publish()
    if !ok { waitForAccess() }
  }
  func waitForAccess() {
    authCheck?.invalidate()
    authCheck = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
      guard let self else {
        timer.invalidate()
        return
      }
      MainActor.assumeIsolated {
        guard self.auto else {
          self.authCheck?.invalidate()
          return
        }
        if AXIsProcessTrusted() {
          self.authCheck?.invalidate()
          self.publish()
          self.bar?.button?.title = "直贴已开启"
          self.clearFeedback()
        }
      }
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if loading { return true }
    if !shelf.showsMenuBar { showSettings() } else if !panel.isVisible { open() }
    return true
  }
  @objc func switched(_ note: Notification) {
    guard panel.isVisible else { return }
    if note.name == NSWorkspace.didActivateApplicationNotification,
      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
      app.processIdentifier == getpid()
    {
      return
    }
    close()
  }
  func isPi(_ window: AXUIElement?) -> Bool {
    guard let window else { return false }
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &value) == .success
    else { return false }
    return Shelf.piTitle(value as? String)
  }
  private var savedLocation: PanelLocation?
  var anchor = NSPoint.zero
  var screenBounds = NSRect.zero
  var centered = false
  func revealPreview(_ c: Clip?) {
    guard let c, panel.isVisible else {
      detail.orderOut(nil)
      return
    }
    let frame = panel.frame
    let bounds = panel.screen?.visibleFrame ?? screenBounds
    let target: NSRect
    if shelf.theme == .glass && shelf.reel, let png = c.png,
      let src = Media.source(png, type: .png), let size = Media.dimensions(src)
    {
      target = FilmLayout.preview(image: size, panel: frame, screen: bounds)
    } else {
      let width = min(360, bounds.width - 20)
      let height = min(270, bounds.height - 20)
      var x = frame.maxX + 8
      if x + width > bounds.maxX { x = frame.minX - width - 8 }
      if x < bounds.minX { x = bounds.maxX - width - 6 }
      let y = max(bounds.minY + 6, min(frame.midY - height / 2, bounds.maxY - height - 6))
      target = NSRect(x: x, y: y, width: width, height: height)
    }
    let view = NSHostingView(rootView: DetailView(item: c, clear: shelf.clearGlass))
    view.sizingOptions = []
    detail.contentView = view
    detail.setFrame(target, display: true)
    if detail.parent == nil { panel.addChildWindow(detail, ordered: .above) }
    detail.orderFront(nil)
  }
  let panel = QuickWindow(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
    backing: .buffered, defer: false)
  private var settingsWindow: NSWindow?
  private(set) var bar: NSStatusItem?
  let statusMenu = NSMenu()
  func configureStatusItem(visible: Bool) {
    guard visible else {
      if let bar {
        bar.menu = nil
        NSStatusBar.system.removeStatusItem(bar)
        self.bar = nil
      }
      return
    }
    guard bar == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.menu = statusMenu
    item.button?.image = NSImage(
      systemSymbolName: !shelf.sample && shelf.paused ? "pause.circle" : "clipboard",
      accessibilityDescription: "OhMyClipboard")
    bar = item
    lastStatus = ""
  }
  @objc func toggleMenuBar() { shelf.showsMenuBar.toggle() }

  @objc func showSettings() {
    if panel.isVisible { close() }
    if settingsWindow == nil {
      let settingsView = QuickSettings(
        shelf: shelf,
        showMenu: { [weak self] in
          self?.statusMenu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        })
      let window = NSWindow(contentViewController: NSHostingController(rootView: settingsView))
      window.title = "OhMyClipboard 设置"
      window.styleMask = [.titled, .closable]
      window.isReleasedWhenClosed = false
      window.center()
      settingsWindow = window
    }
    NSApp.activate(ignoringOtherApps: true)
    settingsWindow?.makeKeyAndOrderFront(nil)
  }

  func bindVisibility() {
    shelf.showsMenuBar = settings.object(forKey: "ShowInMenuBar") as? Bool ?? true
    configureStatusItem(visible: shelf.showsMenuBar)
    shelf.onSettings = { [weak self] in self?.showSettings() }
    shelf.$showsMenuBar.dropFirst().removeDuplicates().sink { [weak self] value in
      guard let self else { return }
      self.settings.set(value, forKey: "ShowInMenuBar")
      self.configureStatusItem(visible: value)
      if value { self.publish() }
    }.store(in: &subscriptions)
  }
  var clock: Timer?
  var shortcut: EventHotKeyRef?
  var handler: EventHandlerRef?
  var last = 0
  var destination: NSRunningApplication?
  var originalWindow: AXUIElement?
  var captureProcess: Process?
  private var thumbnails: ScreenshotShelf?
  @objc func toggleThumbnails() { shelf.showScreenshotThumbnail.toggle() }
  private func configureThumbnails() {
    let controller = ScreenshotShelf(shelf)
    thumbnails = controller
    controller.onDisable = { [weak self] in self?.shelf.showScreenshotThumbnail = false }
    controller.onError = { [weak self] text in
      self?.bar?.button?.title = text
      self?.clearFeedback()
    }
    controller.onCopy = { [weak self] clip in
      guard let self else { return }
      let pb = NSPasteboard.general
      if !clip.put(pb) {
        self.bar?.button?.title = "复制失败"
        self.clearFeedback()
      }
      self.last = pb.changeCount
    }
    shelf.showScreenshotThumbnail =
      settings.object(forKey: "ShowScreenshotThumbnail") as? Bool ?? true
    shelf.$showScreenshotThumbnail.dropFirst().removeDuplicates().sink { [weak self] enabled in
      self?.settings.set(enabled, forKey: "ShowScreenshotThumbnail")
      if !enabled { self?.thumbnails?.dismiss(animated: false) }
    }.store(in: &subscriptions)
    shelf.$items.sink { [weak controller] entries in
      controller?.prune(entries)
    }.store(in: &subscriptions)
  }
  var auto = false, pi = false
  var watch: Any?, layout: AnyCancellable?
  var activationError = false
  var shortcutOptedOut = false
  func applicationDidFinishLaunching(_ note: Notification) {
    NSApp.setActivationPolicy(.accessory)
    statusMenu.delegate = self
    if shelf.sample { configureStatusItem(visible: true) }
    panel.level = .floating
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
    detail.collectionBehavior = panel.collectionBehavior
    for name in [
      NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
      NSWorkspace.screensDidSleepNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(switched(_:)), name: name, object: nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(displayLayoutChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    detail.isOpaque = false
    detail.backgroundColor = .clear
    detail.ignoresMouseEvents = true
    detail.hasShadow = true
    detail.level = .floating
    detail.hidesOnDeactivate = false
    signal(SIGTERM, SIG_IGN)
    let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    stop.setEventHandler { [weak self] in self?.quit() }
    stop.resume()
    terminationSignal = stop
    if shelf.sample { install() } else { startLive() }
  }
  func install(present: Bool = true) {
    panel.isMovableByWindowBackground = false
    savedLocation = shelf.sample ? nil : PanelLocation.read(from: settings)
    shelf.positionSaved = savedLocation != nil
    shelf.onMovePanel = { [weak self] frame in self?.remember(frame) }
    shelf.onResetPosition = { [weak self] in self?.resetPosition() }
    subscriptions.removeAll()
    if !shelf.sample {
      bindVisibility()
      configureThumbnails()
      shelf.theme = PasteTheme(rawValue: settings.string(forKey: "Theme") ?? "") ?? .glass
      shelf.clearGlass = settings.bool(forKey: "Clear")
      pi = settings.bool(forKey: "Pi")
      auto = settings.bool(forKey: "Direct")
      shortcutOptedOut = settings.bool(forKey: "NoShortcut")
    }
    let root = NSHostingView(rootView: OhMyClipboardRoot(shelf: shelf))
    root.sizingOptions = []
    panel.contentView = root
    shelf.onQuit = { NSApp.terminate(nil) }
    shelf.onLive = { [weak self] in
      guard let self, self.shelf.sample else { return }
      guard let lock = InstanceLock(directory: Driver.file.deletingLastPathComponent()) else {
        self.shelf.message = "已有实例或无法访问收藏目录。"
        return
      }
      self.instance = lock
      self.close()
      self.settingsWindow?.close()
      self.settingsWindow = nil
      self.shelf = Shelf(Driver.file, deferRead: true)
      self.startLive()
    }
    shelf.onAccept = { [weak self] record in
      guard let self else { return }
      self.shelf.welcome = false
      if record { self.toggle() }
      self.open()
    }
    shelf.onReveal = { [weak self] item in self?.revealPreview(item) }
    shelf.onCapture = { [weak self] in
      guard let self, !self.shelf.sample else { return }
      self.capture()
    }
    shelf.onClose = { [weak self] in self?.close() }
    shelf.onPaste = { [weak self] c, b in self?.paste(c, only: b) }
    shelf.onToggle = { [weak self] in
      guard let self, !self.shelf.sample else { return }
      self.toggle()
    }
    panel.handle = { [weak self] e in
      guard let self, (self.panel.firstResponder as? NSTextView)?.hasMarkedText() != true else {
        return false
      }
      if e.keyCode == 53 {
        if self.shelf.welcome {
          self.quit()
        } else if self.shelf.editing || self.shelf.preview != nil {
          self.shelf.cancelEdits()
        } else if !self.shelf.query.isEmpty {
          self.shelf.query = ""
        } else {
          self.close()
        }
        return true
      }
      let flags = e.modifierFlags.intersection([.command, .control, .option, .shift])
      if self.shelf.confirming {
        if e.keyCode == 48 && (flags.isEmpty || flags == .shift) {
          self.shelf.confirmSelected.toggle()
        } else if flags.isEmpty && [36, 76, 49].contains(e.keyCode) {
          if self.shelf.confirmSelected {
            self.shelf.confirmAction()
          } else {
            self.shelf.cancelEdits()
          }
        }
        return true
      }
      if self.shelf.welcome || self.shelf.editing { return false }
      if (flags == .command && e.keyCode == 16)
        || (flags.isEmpty && e.keyCode == 49
          && (self.shelf.query.isEmpty || self.shelf.preview != nil))
      {
        guard self.shelf.supportsPreview else { return false }
        self.shelf.preview = self.shelf.preview == nil ? self.shelf.selected : nil
        return true
      }
      if flags == .command, let style = [37: ClipStyle.list, 15: .film, 5: .board][Int(e.keyCode)] {
        self.shelf.switchTo(style)
        return true
      }
      if flags == .command || flags == [.command, .option],
        let symbol = e.charactersIgnoringModifiers,
        let index = Int(symbol), (1...9).contains(index)
      {
        self.shelf.pick(index - 1, copy: e.modifierFlags.contains(.option))
        return true
      }
      if e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command {
        if e.keyCode == 35, let id = self.shelf.selected {
          self.shelf.edit(id) { $0.pinned.toggle() }
          return true
        }
        if e.keyCode == 2, let id = self.shelf.selected {
          self.shelf.requestFavorite(id)
          return true
        }
      }
      if [123, 124, 125, 126, 116, 121].contains(e.keyCode) {
        guard flags.isEmpty else { return false }
        if (e.keyCode == 123 || e.keyCode == 124) && !self.shelf.query.isEmpty
          && self.shelf.preview == nil
        {
          return false
        }
      }
      if self.shelf.board {
        if self.shelf.usesSlots && (e.keyCode == 116 || e.keyCode == 121) {
          self.shelf.turnPage(e.keyCode == 116 ? -1 : 1)
          return true
        }
        if let step = [123: -1, 124: 1, 125: 3, 126: -3][Int(e.keyCode)],
          e.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty
        {
          self.shelf.move(step)
          return true
        }
      }
      if (self.shelf.reel ? [123, 124] : [125, 126]).contains(Int(e.keyCode)) {
        self.shelf.move(e.keyCode == 123 || e.keyCode == 126 ? -1 : 1)
        return true
      }
      if (flags.isEmpty || flags == .option) && (e.keyCode == 36 || e.keyCode == 76) {
        self.shelf.choose(e.modifierFlags.contains(.option))
        return true
      }
      return false
    }
    layout = shelf.$style.dropFirst().sink { [weak self] v in
      if let self, self.panel.isVisible { self.place(v, animate: true) }
    }
    shelf.$theme.dropFirst().sink { [weak self] theme in
      guard let self else { return }
      if !self.shelf.sample { self.settings.set(theme.rawValue, forKey: "Theme") }
      self.revealPreview(nil)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.panel.isVisible else { return }
        self.place(self.shelf.style, animate: true)
        self.shelf.showID += 1
      }
    }.store(in: &subscriptions)
    shelf.$clearGlass.dropFirst().sink { [weak self] clear in
      guard let self, !self.shelf.sample else { return }
      self.settings.set(clear, forKey: "Clear")
    }.store(in: &subscriptions)
    guard present else { return }
    if !shelf.sample && settings.bool(forKey: "Trial") {
      shelf.welcome = false
      if !settings.bool(forKey: "Paused") { toggle() } else if !shortcutOptedOut { register() }
      if auto && !AXIsProcessTrusted() {
        waitForAccess()
      }
      if !shelf.showsMenuBar { showSettings() }
      publish()
      return
    }
    shelf.welcome = !shelf.sample
    centered = true
    if !shelf.showsMenuBar { showSettings() } else { open() }
  }
  @objc func themeItem(_ item: NSMenuItem) {
    guard let title = item.representedObject as? String, let t = PasteTheme(rawValue: title) else {
      return
    }
    shelf.chooseTheme(t)
  }
  @objc func permissions() {
    requestDirect()
    let pane =
      ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
      ? "x-apple.systempreferences:com.apple.preference.security"
      : "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    if !AXIsProcessTrusted(), let url = URL(string: pane) {
      NSWorkspace.shared.open(url)
    }
  }
  @objc func endTrial() {
    for key in ["Trial", "Direct", "Pi", "NoShortcut", "Paused"] {
      settings.removeObject(forKey: key)
    }
    quit()
  }
  @objc func glass() { shelf.clearGlass.toggle() }
  @objc func liveMode() { shelf.onLive?() }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if loading { return }
    func item(_ label: String, _ act: Selector, _ check: Bool = false) {
      let i = menu.addItem(withTitle: label, action: act, keyEquivalent: "")
      i.target = self
      i.state = check ? .on : .off
    }
    if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
      menu.addItem(withTitle: "OhMyClipboard · 构建 \(build)", action: nil, keyEquivalent: "")
    }
    if savedLocation != nil { item("恢复跟随鼠标", #selector(resetPosition)) }
    item("打开 OhMyClipboard" + (shortcut != nil ? "　⌃⌘V" : ""), #selector(open))
    if !shelf.sample {
      item("设置…", #selector(showSettings))
      item("在菜单栏显示", #selector(toggleMenuBar), shelf.showsMenuBar)
    }
    let submenu = NSMenu()
    for t in PasteTheme.allCases {
      let row = submenu.addItem(
        withTitle: t.rawValue, action: #selector(themeItem(_:)), keyEquivalent: "")
      row.target = self
      row.representedObject = t.rawValue
      row.state = shelf.theme == t ? .on : .off
    }
    let theme = menu.addItem(withTitle: "主题", action: nil, keyEquivalent: "")
    theme.submenu = submenu
    if shelf.theme == .glass { item("清透玻璃", #selector(glass), shelf.clearGlass) }
    publish()
    if shelf.sample || shelf.welcome {
      if shelf.sample { item("开始使用…", #selector(liveMode)) }
      item("退出 OhMyClipboard", #selector(quit))
      return
    }
    item(shelf.paused ? "开始记录" : "暂停记录", #selector(toggle))
    if activationError { item("快捷键被占用 · 重试", #selector(register)) }
    menu.addItem(.separator())
    item("区域截屏到剪贴板…", #selector(capture))
    item("显示截图浮窗", #selector(toggleThumbnails), shelf.showScreenshotThumbnail)
    item("速取列表", #selector(list), shelf.style == .list)
    item("胶片视图", #selector(reel), shelf.reel)
    item("收藏夹", #selector(board), shelf.board)
    item("使用全局快捷键 ⌃⌘V", #selector(toggleShortcut), shortcut != nil)
    item("单击自动粘贴", #selector(direct), auto && AXIsProcessTrusted())
    if auto && !AXIsProcessTrusted() { item("授权系统控制以启用直贴…", #selector(permissions)) }
    if #available(macOS 27.3, *), auto {
      let scope = globalAccess ? "整台 Mac" : AXIsProcessTrusted() ? "指定应用" : "未授权"
      menu.addItem(withTitle: "直贴范围 · " + scope, action: nil, keyEquivalent: "")
    }
    item("Ghostty 中仅 Pi 图片使用 ⌃V", #selector(terminal), pi)
    item("在访达中查看本地收藏", #selector(reveal))
    menu.addItem(.separator())
    if settings.bool(forKey: "Trial") { item("结束试用并退出", #selector(endTrial)) }
    item("退出 OhMyClipboard", #selector(quit))
  }
  @objc func capture() {
    guard captureProcess == nil else { return }
    close()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    process.arguments = ["-i", "-c", "-x"]
    process.terminationHandler = { [weak self] _ in
      Task { @MainActor [weak self] in
        self?.captureProcess = nil
        self?.poll()
      }
    }
    do {
      try process.run()
      captureProcess = process
    } catch {
      bar?.button?.title = "无法截屏"
      clearFeedback()
    }
  }
  func focusedWindow(_ app: NSRunningApplication?) -> AXUIElement? {
    guard auto, let app, app.processIdentifier != getpid(), let id = app.bundleIdentifier,
      allowsTarget(id)
    else { return nil }
    var v: CFTypeRef?
    let status = AXUIElementCopyAttributeValue(
      AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute as CFString, &v
    )
    guard status == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func reveal() {
    if FileManager.default.fileExists(atPath: shelf.file.path) {
      NSWorkspace.shared.activateFileViewerSelecting([shelf.file])
    } else {
      bar?.button?.title = "无收藏"
      clearFeedback()
    }
  }
  @objc func terminal() {
    pi.toggle()
    settings.set(pi, forKey: "Pi")
    publish()
  }
  @objc func direct() {
    if auto && AXIsProcessTrusted() {
      auto = false
      settings.set(false, forKey: "Direct")
      publish()
    } else {
      permissions()
    }
  }
  @objc func reel() {
    shelf.switchTo(.film)
    if !panel.isVisible { open() }
  }
  @objc func board() {
    shelf.switchTo(.board)
    if !panel.isVisible { open() }
  }
  @objc func list() {
    shelf.switchTo(.list)
    if !panel.isVisible { open() }
  }
  @objc func toggleShortcut() {
    defer {
      settings.set(shortcutOptedOut, forKey: "NoShortcut")
      publish()
    }
    if let key = shortcut {
      if UnregisterEventHotKey(key) == noErr {
        shortcut = nil
        shortcutOptedOut = true
      }
    } else {
      shortcutOptedOut = false
      register()
    }
  }
  @objc func register() {
    defer { publish() }
    if shortcut != nil { return }
    if handler == nil {
      var evt = EventTypeSpec(
        eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      let ok = InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, ctx in
          guard let event, let ctx else { return OSStatus(eventNotHandledErr) }
          var key = EventHotKeyID()
          guard
            GetEventParameter(
              event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
              nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
            key.signature == 0x5150_4C42
          else { return OSStatus(eventNotHandledErr) }
          MainActor.assumeIsolated {
            Unmanaged<Driver>.fromOpaque(ctx).takeUnretainedValue().flip()
          }
          return noErr
        }, 1, &evt, Unmanaged.passUnretained(self).toOpaque(), &handler)
      if ok != noErr {
        activationError = true
        return
      }
    }
    let id = EventHotKeyID(signature: 0x5150_4C42, id: 7)
    activationError =
      RegisterEventHotKey(
        UInt32(kVK_ANSI_V), UInt32(cmdKey | controlKey), id, GetApplicationEventTarget(), 0,
        &shortcut) != noErr
    if activationError {
      bar?.button?.title = "快捷键冲突"
      clearFeedback()
    }
  }
  @objc func toggle() {
    defer {
      settings.set(shelf.paused, forKey: "Paused")
      publish()
    }
    clock?.invalidate()
    clock = nil
    generation += 1
    waitingTIFF = nil
    shelf.paused.toggle()
    bar?.button?.image = NSImage(
      systemSymbolName: shelf.paused ? "pause.circle" : "clipboard",
      accessibilityDescription: "OhMyClipboard")
    guard !shelf.paused else {
      thumbnails?.dismiss(animated: false)
      return
    }
    if !shortcutOptedOut { register() }
    last = NSPasteboard.general.changeCount
    clock = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.poll() }
    }
    clock?.tolerance = 0.03
  }
  func poll() {
    guard !shelf.sample, !shelf.paused else { return }
    let app = NSWorkspace.shared.frontmostApplication
    poll(
      .general, origin: app?.localizedName ?? "", bundle: app?.bundleIdentifier ?? "",
      pid: app?.processIdentifier)
  }
  func poll(_ pb: NSPasteboard, origin: String, bundle: String, pid: pid_t?) {
    guard !shelf.paused else { return }
    let stamp = pb.changeCount
    guard stamp != last else { return }
    let waiting = stamp == waitingTIFF?.stamp ? waitingTIFF : nil
    if waiting != nil && pendingInputs >= 4 { return }
    waitingTIFF = nil
    let previous = last
    last = stamp
    guard let input = Clip.input(pb, from: origin, bundle: bundle), pb.changeCount == stamp else {
      return
    }
    let external = pid != nil && pid != getpid() && !bundle.isEmpty
    if case .ready(let entry) = input {
      accept(entry, external: external)
      return
    }
    // Only TIFFs occupy conversion slots. Retry the current pasteboard change
    // on a later poll if the queue is full and the contents are unchanged.
    let order = waiting?.order ?? shelf.reserveArrival()
    let copiedAt = waiting?.copiedAt ?? Date()
    guard order > shelf.clearedThrough else { return }
    guard pendingInputs < 4 else {
      waitingTIFF = (stamp, order, copiedAt)
      last = previous
      return
    }
    pendingInputs += 1
    let token = generation
    conversion.async { [weak self] in
      let converted = autoreleasepool { input.resolve() }
      DispatchQueue.main.async {
        guard let self else { return }
        self.pendingInputs -= 1
        guard token == self.generation, !self.shelf.paused, var converted else { return }
        converted.when = copiedAt
        self.accept(converted, external: external, arrival: order)
      }
    }
  }
  private func accept(_ clip: Clip, external: Bool, arrival: UInt64? = nil) {
    var entry = clip
    let shot = entry.png.map(ScreenShot.isCapture) ?? false
    guard shot || external else { return }
    if shot {
      entry.origin = "截屏"
      entry.bundleID = "com.apple.screencaptureui"
    }
    guard let current = shelf.record(entry, arrival: arrival) else { return }
    if shot && shelf.showScreenshotThumbnail {
      thumbnails?.show(current)
    }
  }
  private func remember(_ frame: NSRect) {
    guard !shelf.welcome, let screen = PanelLocation.screen(for: frame) else { return }
    let bounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
    let fit = PanelLocation(frame: frame, bounds: bounds, display: "").frame(
      size: frame.size, in: bounds)
    let saved = PanelLocation(frame: fit, bounds: bounds, display: PanelLocation.identifier(screen))
    savedLocation = saved
    shelf.positionSaved = true
    if !shelf.sample { saved.save(to: settings) }
    screenBounds = bounds
    panel.setFrame(fit, display: true)
    shelf.preview = nil
  }
  @objc private func resetPosition() {
    savedLocation = nil
    shelf.positionSaved = false
    if !shelf.sample { settings.removeObject(forKey: PanelLocation.key) }
    if panel.isVisible {
      setAnchor()
      place(shelf.style, animate: true)
    }
  }
  @objc private func displayLayoutChanged() {
    guard panel.isVisible else { return }
    shelf.preview = nil
    setAnchor()
    place(shelf.style)
  }
  func place(_ style: ClipStyle, animate: Bool = false) {
    let size = shelf.welcome ? NSSize(width: 414, height: 258) : shelf.theme.size(style)
    let frame: NSRect
    if let saved = savedLocation, !shelf.welcome {
      if let screen = NSScreen.screens.first(where: {
        PanelLocation.identifier($0) == saved.display
      }) {
        screenBounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
      }
      frame = saved.frame(size: size, in: screenBounds)
    } else {
      let bounds = screenBounds
      let w = min(bounds.width, size.width)
      let h = min(bounds.height, size.height)
      let x = max(bounds.minX, min(anchor.x - (centered ? w / 2 : 40), bounds.maxX - w))
      let y = max(bounds.minY, min(anchor.y - h, bounds.maxY - h))
      frame = NSRect(x: x, y: y, width: w, height: h)
    }
    if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.21
        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.animator().setFrame(frame, display: true)
      }
    } else {
      panel.setFrame(frame, display: true)
    }
    panel.invalidateShadow()
  }
  private func setAnchor() {
    let point = NSEvent.mouseLocation
    guard
      let bounds = (NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main)?
        .visibleFrame.insetBy(dx: 10, dy: 10)
    else { return }
    screenBounds = bounds
    centered = shelf.sample || shelf.welcome
    anchor =
      centered
      ? NSPoint(
        x: bounds.midX,
        y: bounds.midY + (shelf.welcome ? 129 : shelf.theme.size(shelf.style).height / 2))
      : NSPoint(x: point.x, y: point.y - 8)
    if !centered && anchor.y - shelf.theme.size(shelf.style).height < bounds.minY {
      anchor.y = point.y + 8 + shelf.theme.size(shelf.style).height
    }
  }
  func flip() {
    if panel.isVisible {
      close()
    } else {
      if shelf.board { shelf.switchTo(.list) }
      open()
    }
  }
  @objc func open() {
    detail.orderOut(nil)
    if panel.isVisible { close() }
    destination = shelf.sample ? nil : NSWorkspace.shared.frontmostApplication
    if destination?.processIdentifier == getpid() { destination = nil }
    originalWindow = focusedWindow(destination)
    targetWasPi =
      pi && destination?.bundleIdentifier == "com.mitchellh.ghostty" && isPi(originalWindow)
    shelf.directTarget = auto && originalWindow != nil
    shelf.navigating = false
    publish()
    poll()
    shelf.query = ""
    shelf.historyScope = "最近"
    shelf.scope = shelf.board ? "收藏" : "最近"
    setAnchor()
    shelf.selected =
      shelf.usesSlots ? shelf.dial.compactMap { $0 }.first?.id : shelf.found.first?.id
    if shelf.unsaved {
      shelf.message = "收藏未保存，请检查磁盘空间和权限。"
    } else if !shelf.failed {
      shelf.message = ""
    }
    shelf.feedback = auto && originalWindow != nil ? "单击粘贴 · ⌥ 只复制" : "只复制模式"
    place(shelf.style)
    panel.makeKeyAndOrderFront(nil)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
      let layer = panel.contentView?.layer
    {
      let enter = CASpringAnimation(keyPath: "transform.scale")
      enter.fromValue = 0.966
      enter.toValue = 1
      enter.mass = 1
      enter.stiffness = 430
      enter.damping = 35
      enter.duration = 0.28
      layer.add(enter, forKey: "open")
    }
    shelf.showID += 1
    watch = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in self?.close()
    }
  }
  func close() {
    if let w = watch {
      NSEvent.removeMonitor(w)
      watch = nil
    }
    shelf.cancelEdits()
    detail.orderOut(nil)
    if detail.parent != nil { panel.removeChildWindow(detail) }
    detail.contentView = nil
    panel.orderOut(nil)
  }
  func clearFeedback() {
    let token = UUID()
    feedbackID = token
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
      if self?.feedbackID == token { self?.bar?.button?.title = "" }
    }
  }
  func paste(_ c: Clip, only: Bool, board: NSPasteboard? = nil) {
    guard !shelf.welcome else { return }
    if shelf.sample {
      let now = UUID()
      noticeID = now
      shelf.notice = "已选中 · " + String(c.title.prefix(12))
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.35) { [weak self] in
        if self?.noticeID == now { self?.shelf.notice = "" }
      }
      return
    }
    let target = destination
    thumbnails?.dismiss(animated: false)
    let piImage = targetWasPi && c.image
    close()
    let pb = board ?? NSPasteboard.general
    guard c.put(pb) else {
      bar?.button?.title = "复制失败"
      clearFeedback()
      return
    }
    last = pb.changeCount
    let expected = last
    bar?.button?.title = "已复制"
    clearFeedback()
    let token = feedbackID
    guard target != nil, !only else { return }
    let canPaste = target?.bundleIdentifier.map { allowsTarget($0) } ?? false
    if auto && !canPaste { bar?.button?.title = "已复制 · 未授权此应用" }
    if auto && target?.bundleIdentifier == "com.mitchellh.ghostty" && c.image && !piImage {
      bar?.button?.title = "已复制 · 手动 ⌃V"
    }
    guard auto, canPaste, let app = target, app.processIdentifier != getpid()
    else { return }
    let bundle = app.bundleIdentifier ?? ""
    guard let expectedWindow = originalWindow,
      let flags = Shelf.pasteKey(
        target: bundle, image: c.image, multiline: c.text.contains(where: { $0.isNewline }),
        terminalImage: piImage)
    else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
      guard let self, self.auto, !self.panel.isVisible, !app.isTerminated,
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
        pb.changeCount == expected, let now = self.focusedWindow(app), CFEqual(now, expectedWindow),
        !piImage || (self.pi && self.isPi(now))
      else { return }
      guard let code = PasteLayout.key(for: flags),
        let source = CGEventSource(stateID: .privateState),
        let down = CGEvent(
          keyboardEventSource: source, virtualKey: code, keyDown: true),
        let up = CGEvent(
          keyboardEventSource: source, virtualKey: code, keyDown: false)
      else {
        self.manualPasteHint(flags)
        return
      }

      down.flags = flags
      up.flags = flags
      down.postToPid(app.processIdentifier)
      up.postToPid(app.processIdentifier)
      if self.feedbackID == token { self.bar?.button?.title = "" }
    }
  }
  func manualPasteHint(_ flags: CGEventFlags) {
    let shortcut = flags.contains(.maskControl) ? "⌃V" : "⌘V"
    let view = NSHostingView(
      rootView: Text("已复制，请手动按 \(shortcut) 粘贴")
        .font(.callout).padding(.horizontal, 16).padding(.vertical, 10).background(
          .regularMaterial, in: Capsule()))
    let size = view.fittingSize
    detail.contentView = view
    detail.setFrame(
      NSRect(
        x: panel.frame.midX - size.width / 2, y: panel.frame.midY - size.height / 2,
        width: size.width, height: size.height), display: true)
    detail.orderFront(nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self, weak view] in
      guard let self, let view, self.detail.contentView === view else { return }
      self.detail.orderOut(nil)
      self.detail.contentView = nil
    }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !shelf.sample, !shelf.writer.flush() else { return .terminateNow }
    let warning = NSAlert()
    warning.messageText = "部分收藏修改未能保存"
    warning.informativeText = "退出会丢失未保存的修改。请检查磁盘空间和目录权限后重试。"
    warning.addButton(withTitle: "返回")
    warning.addButton(withTitle: "仍然退出").hasDestructiveAction = true
    return warning.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
  }
  func applicationWillTerminate(_ note: Notification) {
    generation += 1
    if let process = captureProcess, process.isRunning {
      process.terminationHandler = nil
      process.terminate()
    }
    shelf.writer.flush()
    thumbnails?.dismiss(animated: false)
    authCheck?.invalidate()
    if !shelf.sample {
      settings.removeObject(forKey: "RuntimeStatus")
      settings.removeObject(forKey: "RuntimePID")
    }
    clock?.invalidate()
    if let shortcut { UnregisterEventHotKey(shortcut) }
    if let handler { RemoveEventHandler(handler) }
  }
}
#if SELF_TEST
  try MainActor.assumeIsolated {
    guard CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--self-test" else {
      exit(2)
    }
    try verify(URL(fileURLWithPath: CommandLine.arguments[2]))
  }
#else
  MainActor.assumeIsolated {
    let app = NSApplication.shared
    let driver: Driver
    if CommandLine.arguments.contains("--preview") {
      driver = Driver(shelf: .sandbox())
    } else {
      guard let lock = InstanceLock(directory: Driver.file.deletingLastPathComponent()) else {
        NSLog("OhMyClipboard is running or its support directory is not writable.")
        exit(1)
      }
      driver = Driver(shelf: Shelf(Driver.file, deferRead: true), instance: lock)
    }
    app.delegate = driver
    withExtendedLifetime(driver) { app.run() }
  }
#endif
