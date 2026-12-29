import AppKit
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
  let driver = Driver(shelf: model)
  driver.bar.isVisible = false
  defer { NSStatusBar.system.removeStatusItem(driver.bar) }
  driver.install(present: false)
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
  model.chooseTheme(.ticket)
  precondition(key(49) && model.preview != nil)
  let start = model.preview
  precondition(
    key(125) && model.navigating && model.preview == model.selected && start != model.preview)
  precondition(key(53) && model.preview == nil)
  model.switchTo(.film)
  model.query = "abc"
  precondition(!key(123) && !key(124, .shift) && !key(124, .command))
  model.query = ""
  model.switchTo(.board)
  precondition(!key(125, .option))
  for theme in [PasteTheme.dial, .classic] {
    model.chooseTheme(theme)
    precondition(!key(49) && !key(16, .command) && model.preview == nil)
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
