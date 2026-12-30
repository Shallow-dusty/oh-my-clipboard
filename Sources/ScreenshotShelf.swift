import AppKit
import ImageIO
import OSLog
import SwiftUI
import UniformTypeIdentifiers

enum ScreenShot {
  static func isCapture(_ data: Data) -> Bool {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
      let exif = props[kCGImagePropertyExifDictionary as String] as? [String: Any],
      let note = exif[kCGImagePropertyExifUserComment as String] as? String
    else { return false }
    return note.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "screenshot"
  }

  static func thumbnail(_ bytes: Data) -> NSImage? {
    guard let src = CGImageSourceCreateWithData(bytes as CFData, nil),
      let cg = CGImageSourceCreateThumbnailAtIndex(
        src, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 512,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    else { return nil }
    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
  }
  static func frame(for size: NSSize, on screen: NSRect) -> NSRect {
    let scale = min(190 / max(size.width, 1), 126 / max(size.height, 1))
    let w = max(54, round(size.width * scale)) + 8
    let h = max(40, round(size.height * scale)) + 8
    return NSRect(x: screen.maxX - w - 32, y: screen.minY + 10, width: w + 20, height: h + 28)
  }
  @MainActor static func name(_ date: Date) -> String {
    let df = DateFormatter()
    df.locale = Locale(identifier: "en_US_POSIX")
    df.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
    return tr(.screenshot) + " " + df.string(from: date) + ".png"
  }
  @MainActor static func save(_ data: Data, when: Date, in window: NSWindow? = nil) {
    let dialog = NSSavePanel()
    dialog.allowedContentTypes = [.png]
    dialog.nameFieldStringValue = name(when)
    dialog.canCreateDirectories = true
    let finish: (NSApplication.ModalResponse) -> Void = { result in
      guard result == .OK, let url = dialog.url else { return }
      do { try data.write(to: url, options: .atomic) } catch { NSApp.presentError(error) }
    }
    if let window {
      dialog.beginSheetModal(for: window, completionHandler: finish)
    } else {
      NSApp.activate(ignoringOtherApps: true)
      dialog.begin(completionHandler: finish)
    }
  }
}

// Fallback for destinations supporting native file promises when a URL cannot be staged.
final class PNGPromise: NSFilePromiseProvider, NSFilePromiseProviderDelegate {
  let data: Data
  let name: String
  @MainActor init(_ data: Data, when: Date) {
    self.data = data
    name = ScreenShot.name(when)
    super.init()
    fileType = UTType.png.identifier
    delegate = self
  }
  func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String)
    -> String
  { name }
  func filePromiseProvider(
    _ provider: NSFilePromiseProvider, writePromiseTo url: URL,
    completionHandler handler: @escaping (Error?) -> Void
  ) {
    do {
      try data.write(to: url, options: .withoutOverwriting)
      handler(nil)
    } catch { handler(error) }
  }
  override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
    super.writableTypes(for: pasteboard) + [.png, .tiff]
  }
  override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
    if type == .png { return data }
    if type == .tiff { return NSImage(data: data)?.tiffRepresentation }
    return super.pasteboardPropertyList(forType: type)
  }
}

struct ThumbnailClock {
  static let duration: TimeInterval = 5
  private(set) var remaining: TimeInterval = duration
  private(set) var started: TimeInterval?
  mutating func reset(_ now: TimeInterval, paused: Bool) {
    remaining = Self.duration
    started = paused ? nil : now
  }
  mutating func hold(_ now: TimeInterval) {
    guard let start = started else { return }
    remaining = max(0, remaining - (now - start))
    started = nil
  }
  mutating func resume(_ now: TimeInterval) {
    guard started == nil else { return }
    started = now
  }
  func due(_ now: TimeInterval) -> Bool {
    guard let start = started else { return false }
    return now - start >= remaining
  }
}

private final class ThumbnailPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

@MainActor final class ScreenshotShelf: NSObject, NSMenuDelegate {
  struct Card {
    let clip: Clip
    let image: NSImage
  }
  let shelf: Shelf
  private let log = Logger(subsystem: "local.quickpaste.glass", category: "Thumbnail")
  private let panel = ThumbnailPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  private let face = ThumbnailFace()
  private var lifetime = ThumbnailClock()
  private let pointer: () -> NSPoint
  private var timer: Timer?
  private var revision = 0
  private var hovered = false, trackingMenu = false, dragging = false
  private var held: Bool { hovered || trackingMenu || dragging }
  private var deferred: [Clip] = []
  private(set) weak var editor: NSWindow?
  private var editors: [NSWindow] = []
  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
  private(set) var cards: [Card] = []
  var first: Clip? { cards.first?.clip }
  var visible: Bool { panel.isVisible }
  var frame: NSRect { panel.frame }
  var onCopy: ((Clip) -> Void)?
  var onDisable: (() -> Void)?
  var onError: ((String) -> Void)?
  init(_ shelf: Shelf, pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation }) {
    self.shelf = shelf
    self.pointer = pointer
    super.init()
    face.owner = self
    panel.contentView = face
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.level = .floating
    panel.isExcludedFromWindowsMenu = true
    panel.collectionBehavior = [
      .moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle,
    ]
    panel.animationBehavior = .none
    panel.title = tr(.thumbnailTitle)
    panel.identifier = NSUserInterfaceItemIdentifier("OMCScreenshotThumbnail")
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(screenChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(screenChanged), name: NSWorkspace.screensDidSleepNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }
  func updateLanguage() {
    panel.title = tr(.thumbnailTitle)
    face.updateLanguage()
    for window in editors { window.title = tr(.screenshot) }
  }
  @objc private func screenChanged() { dismiss(animated: false) }
  func prune(_ items: [Clip]) {
    let ids = Set(items.map(\.id))
    deferred.removeAll { !ids.contains($0.id) }
    guard !cards.isEmpty else { return }
    if let top = first, !ids.contains(top.id) {
      dismiss(animated: false)
      return
    }
    cards.removeAll { !ids.contains($0.clip.id) }
    face.needsDisplay = true
  }
  func show(_ clip: Clip, screen: NSScreen? = nil) {
    if dragging || trackingMenu {
      deferred.removeAll { $0.id == clip.id }
      deferred.append(clip)
      if deferred.count > 5 { deferred.removeFirst() }
      return
    }
    guard let bytes = clip.png, let image = ScreenShot.thumbnail(bytes) else { return }
    guard
      let display = screen ?? NSScreen.screens.first(where: { $0.frame.contains(pointer()) })
        ?? NSScreen.main
    else { return }
    cards.removeAll { $0.clip.id == clip.id }
    cards.insert(Card(clip: clip, image: image), at: 0)
    cards = Array(cards.prefix(5))
    showFront(on: display)
    log.info(
      "Presented screenshot thumbnail; stack=\(self.cards.count, privacy: .public) key=\(self.panel.isKeyWindow,privacy:.public)"
    )
  }
  private func showFront(on screen: NSScreen) {
    guard let next = cards.first else { return }
    revision += 1
    let entering = !visible || panel.ignoresMouseEvents
    let target = ScreenShot.frame(for: next.image.size, on: screen.visibleFrame)
    panel.setFrame(target, display: true)
    panel.alphaValue = 1
    panel.ignoresMouseEvents = false
    face.needsDisplay = true
    panel.invalidateShadow()
    if shelf.sample {
      panel.alphaValue = 0
      panel.ignoresMouseEvents = true
      panel.orderBack(nil)
    } else if entering && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      panel.setFrameOrigin(NSPoint(x: target.minX + 22, y: target.minY))
      panel.alphaValue = 0
      panel.orderFrontRegardless()
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.18
        ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.animator().setFrameOrigin(target.origin)
        panel.animator().alphaValue = 1
      }
    } else {
      panel.orderFrontRegardless()
    }
    hovered = target.contains(pointer())
    lifetime.reset(now, paused: held)
    if timer == nil {
      let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] timer in
        guard let self else {
          timer.invalidate()
          return
        }
        MainActor.assumeIsolated { self.tick() }
      }
      timer = t
      RunLoop.main.add(t, forMode: .common)
    }
  }
  private func tick() {
    guard visible else { return }
    if !trackingMenu && !dragging { hover(frame.contains(pointer())) }
    if lifetime.due(now) { dismiss() }
  }
  func hover(_ value: Bool) {
    guard value != hovered else { return }
    hovered = value
    face.needsDisplay = true
    updateHold()
  }
  var showControls: Bool { hovered && !dragging }
  func drag(_ value: Bool) {
    dragging = value
    updateHold()
  }
  private func updateHold() {
    if held { lifetime.hold(now) } else { lifetime.resume(now) }
    if !deferred.isEmpty && !trackingMenu && !dragging {
      let queued = deferred
      deferred.removeAll()
      for clip in queued { show(clip) }
    }
  }
  func dismiss(animated: Bool = true) {
    revision += 1
    let serial = revision
    timer?.invalidate()
    timer = nil
    deferred.removeAll()
    hovered = false
    trackingMenu = false
    dragging = false
    guard !cards.isEmpty else {
      panel.orderOut(nil)
      return
    }
    cards.removeAll()
    panel.ignoresMouseEvents = true
    let done: @MainActor @Sendable () -> Void = { [weak self] in
      guard let self, self.revision == serial else { return }
      self.panel.orderOut(nil)
      self.log.info("Dismissed screenshot thumbnail")
    }
    if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.16
        ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
        panel.animator().alphaValue = 0
        panel.animator().setFrameOrigin(NSPoint(x: frame.minX + 36, y: frame.minY))
      } completionHandler: {
        MainActor.assumeIsolated { done() }
      }
    } else {
      done()
    }
  }
  func removeFront() {
    if cards.count <= 1 {
      dismiss()
      return
    }
    cards.removeFirst()
    if let s = panel.screen ?? NSScreen.main { showFront(on: s) }
  }
  func rotate(_ index: Int) {
    guard cards.indices.contains(index), let screen = panel.screen ?? NSScreen.main else { return }
    let next = cards.remove(at: index)
    cards.insert(next, at: 0)
    showFront(on: screen)
  }
  func preview() {
    guard let c = first, let data = c.png, let img = NSImage(data: data) else { return }
    let screen = panel.screen ?? NSScreen.main
    dismiss(animated: false)
    let available = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1080, height: 800)
    let w = min(available.width - 48, max(620, min(1050, img.size.width + 32)))
    let h = min(available.height - 76, max(370, min(760, img.size.height + 106)))
    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: w, height: h),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
    )
    win.isReleasedWhenClosed = false
    win.title = tr(.screenshot)
    win.minSize = NSSize(width: 540, height: 320)
    win.setFrameOrigin(
      NSPoint(x: available.midX - win.frame.width / 2, y: available.midY - win.frame.height / 2))
    let content = ShotEditor(
      image: img, raw: data, when: c.when,
      save: { [weak win] data in
        ScreenShot.save(data, when: c.when, in: win)
      },
      copy: { [weak self] bytes in
        self?.copyResult(bytes, source: c)
      }, edited: { [weak win] dirty in win?.isDocumentEdited = dirty },
      cancel: { [weak win] in win?.performClose(nil) },
      done: { [weak win] in win?.close() })
    let root = NSHostingView(rootView: content)
    root.sizingOptions = []
    win.contentView = root
    win.delegate = self
    editors.append(win)
    editor = win
    if !shelf.sample {
      NSApp.activate(ignoringOtherApps: true)
      win.makeKeyAndOrderFront(nil)
    } else {
      win.displayIfNeeded()
    }
  }
  func copyResult(_ bytes: Data, source: Clip) {
    if bytes == source.png {
      onCopy?(source)
      return
    }
    let result = Clip(png: bytes, origin: "截屏标注")
    onCopy?(result)
    guard !shelf.paused else { return }
    guard bytes.count <= Media.maxPNG else {
      onError?(tr(.overSize))
      return
    }
    shelf.record(result)
  }
  func makeMenu() -> NSMenu {
    let menu = NSMenu()
    menu.delegate = self
    guard let clip = first else { return menu }
    let live = shelf.items.first { $0.id == clip.id } ?? clip
    func add(_ label: String, _ action: Selector, _ icon: String) {
      let item = menu.addItem(withTitle: label, action: action, keyEquivalent: "")
      item.target = self
      item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
    }
    if cards.count > 1 {
      for (n, card) in cards.enumerated() {
        let title = card.clip.when.formatted(
          .dateTime.hour().minute().second().locale(Interface.shared.locale))
        let item = menu.addItem(
          withTitle: tr(.screenshot) + " " + title, action: #selector(chooseShot(_:)),
          keyEquivalent: "")
        item.target = self
        item.representedObject = card.clip.id
        let thumb = card.image.copy() as! NSImage
        let scale = min(48 / max(1, thumb.size.width), 32 / max(1, thumb.size.height))
        thumb.size = NSSize(width: thumb.size.width * scale, height: thumb.size.height * scale)
        item.image = thumb
        item.state = n == 0 ? .on : .off
      }
      menu.addItem(.separator())
    }
    add(tr(.openMarkup), #selector(openShot), "pencil.tip.crop.circle")
    add(tr(.saveAs), #selector(saveShot), "square.and.arrow.down")
    add(tr(.copyImage), #selector(copyShot), "doc.on.doc")
    menu.addItem(.separator())
    add(live.pinned ? tr(.unpin) : tr(.pin), #selector(pinShot), "pin")
    if live.starred && live.hasFavoriteDetails {
      let item = menu.addItem(withTitle: tr(.removeFavorite), action: nil, keyEquivalent: "")
      item.image = NSImage(systemSymbolName: "bookmark.slash", accessibilityDescription: nil)
      let confirm = NSMenu()
      confirm.addItem(withTitle: tr(.removeDetails), action: nil, keyEquivalent: "")
      confirm.addItem(withTitle: tr(.confirmRemove), action: #selector(starShot), keyEquivalent: "")
        .target =
        self
      item.submenu = confirm
    } else {
      add(
        live.starred ? tr(.removeFavorite) : tr(.addFavorite), #selector(starShot),
        live.starred ? "bookmark.slash" : "bookmark")
    }
    menu.addItem(.separator())
    add(tr(.hideThumbnail), #selector(hideShot), "xmark")
    add(tr(.disableThumbnail), #selector(disable), "eye.slash")
    return menu
  }
  func menuWillOpen(_ menu: NSMenu) {
    trackingMenu = true
    updateHold()
  }
  func menuDidClose(_ menu: NSMenu) {
    DispatchQueue.main.async { [weak self] in
      self?.trackingMenu = false
      self?.updateHold()
    }
  }
  @objc private func chooseShot(_ sender: NSMenuItem) {
    if let id = sender.representedObject as? UUID,
      let n = cards.firstIndex(where: { $0.clip.id == id })
    {
      rotate(n)
    }
  }
  @objc func openShot() { preview() }
  @objc func saveShot() {
    guard let shot = first, let bytes = shot.png else { return }
    dismiss(animated: false)
    ScreenShot.save(bytes, when: shot.when)
  }
  @objc func copyShot() {
    if let c = first { onCopy?(c) }
    dismiss()
  }
  @objc func pinShot() {
    if let c = first {
      shelf.pin(c.id)
      feedback()
    }
  }
  @objc func starShot() {
    if let c = first {
      shelf.star(c.id)
      feedback()
    }
  }
  private func feedback() {
    if !shelf.message.isEmpty { onError?(shelf.message) }
    lifetime.reset(now, paused: held)
  }
  @objc func hideShot() { dismiss() }
  @objc func disable() { onDisable?() }
}

extension ScreenshotShelf: NSWindowDelegate {
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard sender.isDocumentEdited else { return true }
    if sender.attachedSheet == nil {
      let alert = NSAlert()
      alert.messageText = tr(.discardTitle)
      alert.informativeText = tr(.discardBody)
      alert.addButton(withTitle: tr(.keepEditing))
      alert.addButton(withTitle: tr(.discard)).hasDestructiveAction = true
      alert.beginSheetModal(for: sender) { [weak sender] response in
        if response == .alertSecondButtonReturn { sender?.close() }
      }
    }
    return false
  }
  func windowWillClose(_ notification: Notification) {
    if let win = notification.object as? NSWindow {
      editors.removeAll { $0 === win }
      if win === editor { editor = nil }
    }
  }
}
