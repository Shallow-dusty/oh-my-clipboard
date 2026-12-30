import AppKit
import Carbon.HIToolbox
import ImageIO

@MainActor func verifyAudit(_ dir: URL) throws {
  let fm = FileManager.default
  let test = dir.appendingPathComponent("storage-\(UUID())", isDirectory: true)
  defer { try? fm.removeItem(at: test) }
  guard let lease = InstanceLock(directory: test) else { preconditionFailure("lock") }
  withExtendedLifetime(lease) { precondition(InstanceLock(directory: test) == nil) }
  let file = test.appendingPathComponent("favorites.plist")
  let data = Data("invalid".utf8)
  try data.write(to: file)
  let damaged = Shelf(file)
  precondition(damaged.failed && !damaged.change { $0.removeAll() })
  let original = try Data(contentsOf: file)
  precondition(original == data)
  let seed = Clip(text: "saved", origin: "QA", starred: true)
  let legacy = PropertyListEncoder()
  legacy.outputFormat = .xml
  try legacy.encode([seed]).write(to: file)
  let live = Shelf(file)
  precondition(!live.failed && live.items.first?.text == "saved")
  for i in 1...50 { live.edit(seed.id) { $0.alias = String(i) } }
  precondition(live.writer.flush())
  let output = try Data(contentsOf: file)
  precondition(output.starts(with: Data("bplist".utf8)) && Shelf(file).items.first?.alias == "50")
  for (url, permissions) in [(file, 0o600), (test, 0o700)] {
    let attr = try fm.attributesOfItem(atPath: url.path)
    precondition((attr[.posixPermissions] as? NSNumber)?.intValue == permissions)
  }
  let properties = try file.resourceValues(forKeys: [.isExcludedFromBackupKey])
  precondition(properties.isExcludedFromBackup == true)
  print(
    "PASS exclusive lock, corruption protection, XML migration, serial writes, 0600/0700 and backup exclusion"
  )

  let model = Shelf(test.appendingPathComponent("isolated.plist"))
  model.sample = true
  var big = Clip(text: String(repeating: "z", count: 1024 * 1024), origin: "QA")
  for n in 0..<80 {
    big.id = UUID()
    big.text.replaceSubrange(
      big.text.startIndex...big.text.startIndex, with: String(UnicodeScalar(33 + n)!))
    model.record(big)
  }
  precondition(model.items.count == 72)
  model.items = []
  big.starred = true
  precondition(model.change { $0 = Array(repeating: big, count: 256) })
  precondition(!model.change { $0.append(big) } && model.items.count == 256)
  model.items = []
  precondition(Clip(text: " #3Fe ", origin: "QA").colorSample != nil)
  precondition(Clip(text: "  HTTP://example.org  ", origin: "QA").isLink)
  print("PASS 72/256 MiB limits and shared content classification")

  let pb = NSPasteboard.withUniqueName()
  defer { pb.releaseGlobally() }
  for marker in [
    "com.apple.is-remote-clipboard", "org.nspasteboard.source", "com.agilebits.onepassword",
  ] {
    let one = NSPasteboardItem()
    let two = NSPasteboardItem()
    one.setString("public", forType: .string)
    two.setString("com.agilebits.onepassword", forType: .init(marker))
    pb.clearContents()
    precondition(pb.writeObjects([one, two]))
    precondition(Clip.input(pb, from: "QA", bundle: "browser") == nil)
  }
  for id in [
    "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm", "dev.warp.Warp-Preview",
    "com.googlecode.iterm2.nightly",
  ] {
    precondition(
      Shelf.pasteKey(target: id, image: false, multiline: true, terminalImage: false) == nil)
  }
  precondition(!Media.validPNG(Data("not an image".utf8)))
  let extended = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
  let context = InkMark.renderContext(width: 4, height: 4, color: extended)
  precondition(
    context?.bitsPerComponent == 8 && !CGColorSpaceUsesExtendedRange(context!.colorSpace!))
  print("PASS multi-item private markers, terminal safety and extended RGB fallback")

  print(
    "Current keyboard layout supports paste:", PasteLayout.key(for: .maskCommand) != nil,
    "and Pi image shortcut:", PasteLayout.key(for: .maskControl) != nil)
  for flags: CGEventFlags in [.maskControl, .maskCommand] {
    let ascii = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
    let resolved = PasteLayout.key(for: flags, current: nil, fallback: ascii)
    precondition(resolved == PasteLayout.key(for: flags, current: ascii, fallback: nil))
    precondition(PasteLayout.key(for: flags, current: nil, fallback: nil) == nil)
    print("Synthetic missing layout, ASCII fallback:", resolved != nil)
  }
  let driver = Driver(shelf: model)
  driver.configureStatusItem(visible: false)
  precondition(driver.bar == nil)
  print("PASS hidden launch creates no menu bar item")
  driver.install(present: false)
  precondition(!driver.panel.canBecomeKey && !driver.panel.isVisible)
  print("PASS isolated test panel never takes keyboard focus")
  driver.panel.alphaValue = 0
  model.paused = false
  func poll() { driver.poll(pb, origin: "QA", bundle: "sample", pid: 99999) }
  driver.last = -1
  poll()
  precondition(model.items.isEmpty)
  precondition(seed.put(pb))
  poll()
  let id = model.items.first!.id
  poll()
  precondition(model.items.count == 1 && model.items[0].id == id)
  model.sample = false
  driver.paste(Clip(text: "paste-test", origin: "QA"), only: true, board: pb)
  poll()
  precondition(pb.string(forType: .string) == "paste-test" && model.items.count == 1)
  model.sample = true
  let image = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  image.bitmapData?.initialize(repeating: 0, count: image.bytesPerRow * image.pixelsHigh)
  pb.clearContents()
  precondition(pb.setData(image.tiffRepresentation!, forType: .tiff))
  poll()
  precondition(seed.put(pb))
  poll()
  let limit = Date().addingTimeInterval(3)
  while driver.pendingInputs > 0 && Date() < limit {
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  }
  precondition(
    driver.pendingInputs == 0 && model.items.count == 2 && model.items.first?.id == id
      && model.items.last?.image == true)
  print("PASS asynchronous TIFF conversion preserves capture order")
  let raw = image.tiffRepresentation!
  func enqueueImage() {
    pb.clearContents()
    precondition(pb.setData(raw, forType: .tiff))
    poll()
  }
  func drain() {
    let deadline = Date().addingTimeInterval(4)
    while driver.pendingInputs > 0 && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    precondition(driver.pendingInputs == 0)
  }
  for count in [1, 4] {
    model.items = []
    driver.conversion.suspend()
    for _ in 0..<count { enqueueImage() }
    precondition(driver.pendingInputs == count)
    let messages = (1...5).map { "copy-\($0)" }
    for text in messages {
      precondition(Clip(text: text, origin: "QA").put(pb))
      poll()
    }
    precondition(model.items.map(\.text) == messages.reversed() && driver.pendingInputs == count)
    driver.conversion.resume()
    drain()
    precondition(model.items.count == 6 && model.items.last?.image == true)
    precondition(model.items.prefix(5).map(\.text) == messages.reversed())
    print("PASS \(count) pending TIFF(s), all five texts immediately visible and correctly ordered")
  }
  driver.conversion.suspend()
  for _ in 1...5 { enqueueImage() }
  precondition(driver.pendingInputs == 4 && driver.last != pb.changeCount)
  driver.conversion.resume()
  drain()
  poll()
  drain()
  precondition(driver.last == pb.changeCount && model.items.first?.image == true)
  print("PASS unchanged fifth TIFF retries when a conversion slot opens")
  let picture = model.items.first!
  driver.conversion.suspend()
  enqueueImage()
  precondition(picture.put(pb))
  poll()
  precondition(seed.put(pb))
  poll()
  driver.conversion.resume()
  drain()
  precondition(model.items.first?.text == seed.text && model.items[1].id == picture.id)
  precondition(model.items.filter(\.image).count == 1)
  print("PASS late TIFF cannot overtake a newer duplicate PNG")
  var loaded: NSImage?
  Task { @MainActor in loaded = await Thumbnails.shared.image(picture, pixels: 128) }
  let timeout = Date().addingTimeInterval(3)
  while loaded == nil && Date() < timeout {
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  }
  driver.close()
  precondition(loaded != nil && Thumbnails.shared.cached(picture, pixels: 128) === loaded)
  driver.conversion.suspend()
  enqueueImage()
  model.askClear(.history)
  model.confirmClear()
  driver.conversion.resume()
  drain()
  precondition(Thumbnails.shared.cached(picture, pixels: 128) == nil && model.items.isEmpty)
  print("PASS warm thumbnail across close, clear evicts cache and cancels older TIFF")

  model.resetSamples()
  var pastes = 0
  model.onPaste = { _, _ in pastes += 1 }
  func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ value: String = "") -> Bool {
    let event = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
      windowNumber: driver.panel.windowNumber, context: nil, characters: value,
      charactersIgnoringModifiers: value, isARepeat: false, keyCode: code)!
    return driver.panel.handle?(event) == true
  }
  model.openGroups()
  model.beginGroupEdit(.create)
  precondition(key(53) && model.groupEdit == nil && model.managingGroups)
  precondition(model.createGroup("Team"))
  model.beginGroupEdit(.rename("Team"))
  model.folder = "Draft"
  precondition(key(53) && model.groups.contains("Team") && !model.groups.contains("Draft"))
  model.askDeleteGroup("Team")
  precondition(
    key(36) && model.groups.contains("Team") && model.managingGroups && !model.confirming)
  model.askDeleteGroup("Team")
  precondition(key(48) && key(36) && !model.groups.contains("Team") && model.managingGroups)
  precondition(key(53) && !model.managingGroups && pastes == 0)
  print("PASS group editor Escape, cancel by default, Tab and Return to delete, no paste")
  for theme in PasteTheme.allCases {
    model.chooseTheme(theme)
    model.filter(Shelf.pinnedScope)
    let pinned = model.selected!
    precondition(key(49) && model.preview == pinned)
    precondition(
      key(35, .command) && model.preview == nil && model.selected == nil && model.found.isEmpty)
    model.pin(pinned)
    model.filter("最近")
  }
  print("PASS unpin in filtered preview clears stale state across three themes")
  precondition(BoardLayout.restored(nil, legacyTheme: "转盘") == .wheel)
  precondition(BoardLayout.restored(nil, legacyTheme: "初版") == .grid)
  precondition(BoardLayout.restored("grid", legacyTheme: "转盘") == .grid)
  precondition(BoardLayout.restored("wheel", legacyTheme: "纸签") == .wheel)
  precondition(PasteTheme.restored("初版") == .glass && PasteTheme.restored("转盘") == .darkroom)
  precondition(PasteTheme.allCases.count == 3 && PasteTheme.restored(nil) == .glass)
  precondition(PasteTheme.allCases.allSatisfy { PasteTheme.restored($0.rawValue) == $0 })
  let menu = NSMenu()
  driver.menuNeedsUpdate(menu)
  precondition(
    menu.item(withTitle: tr(.appearance))?.submenu?.items.map(\.title)
      == PasteTheme.allCases.map(\.label))
  for item in menu.item(withTitle: tr(.appearance))!.submenu!.items {
    driver.themeItem(item)
    precondition(
      model.theme.label == item.title && model.theme.rawValue == item.representedObject as? String)
  }
  print("PASS native theme menu, legacy appearance and independent board layout migration")
  let marked = model.items[1].id
  let savedID = model.showID
  model.reserve(marked, at: 1)
  model.switchTo(.board)
  model.filter("收藏")
  model.selected = marked
  model.preview = marked
  var quickPick: UUID?
  model.onPaste = { clip, _ in quickPick = clip.id }
  for theme in PasteTheme.allCases {
    model.chooseTheme(theme)
    precondition(
      model.showID == savedID && model.style == .board && model.scope == "收藏"
        && model.selected == marked && model.preview == marked)
    for layout in BoardLayout.allCases {
      model.boardLayout = layout
      quickPick = nil
      precondition(key(18, .command, "1") && quickPick == marked)
      precondition(model.preview == marked && model.scope == "收藏")
    }
    model.naming = marked
    model.nickname = "draft"
    model.chooseTheme(theme == .glass ? .ticket : .glass)
    precondition(model.naming == marked && model.nickname == "draft")
    model.naming = nil
  }
  model.cancelEdits()
  model.boardLayout = .grid
  model.switchTo(.list)
  let term = String(tr(.train).prefix(2))
  model.query = term
  model.filter("图片")
  let selectedImage = model.selected
  for theme in PasteTheme.allCases {
    model.chooseTheme(theme)
    precondition(
      model.query == term && model.scope == "图片" && selectedImage != nil
        && model.selected == selectedImage)
  }
  model.reserve(marked, at: nil)
  model.query = ""
  model.filter("最近")
  model.onPaste = { _, _ in pastes += 1 }
  print(
    "PASS three appearances preserve searches, editing, preview, selection and the same assigned shortcut"
  )
  model.chooseTheme(.ticket)
  precondition(key(49) && model.preview != nil)
  let start = model.preview
  precondition(
    key(125) && model.preview == model.selected && start != model.preview)
  precondition(key(53) && model.preview == nil)
  model.switchTo(.film)
  model.query = "abc"
  precondition(!key(123) && !key(124, .shift) && !key(124, .command))
  model.query = ""
  model.switchTo(.board)
  precondition(!key(125, .option))
  for theme in PasteTheme.allCases {
    model.chooseTheme(theme)
    precondition(key(49) && model.preview == model.selected && model.preview != nil)
    precondition(key(16, .command) && model.preview == nil)
  }
  precondition(!key(18, [.shift, .command], "1") && !key(18, [.control, .command], "1"))
  let first = model.items.first!.id
  model.removeRequest(first)
  precondition(key(36) && !model.confirming && model.items.first?.id == first)
  model.removeRequest(first)
  precondition(
    key(48) && key(49) && !model.confirming && model.items.first?.id != first && pastes == 0)
  print(
    "PASS Driver.poll, copy-only paste, keyboard routing, preview, modifiers, confirmation safety")
}
