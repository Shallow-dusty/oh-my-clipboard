import AppKit
import ImageIO
import UniformTypeIdentifiers

@MainActor func verifyScreenshots(_ directory: URL) throws {
  let demo = Shelf.sandbox()
  demo.paused = false
  let plain = demo.items.compactMap(\.png).first!
  let input = CGImageSourceCreateWithData(plain as CFData, nil)!
  let bitmap = CGImageSourceCreateImageAtIndex(input, 0, nil)!
  let payload = NSMutableData()
  let output = CGImageDestinationCreateWithData(payload, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(
    output, bitmap,
    [kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "Screenshot"]]
      as CFDictionary)
  precondition(CGImageDestinationFinalize(output))
  let png = payload as Data
  precondition(!ScreenShot.isCapture(plain) && ScreenShot.isCapture(png))
  precondition(!ScreenShot.isCapture(Data()))
  let t = ScreenShot.thumbnail(png)!
  let bounds = NSRect(x: -1440, y: 220, width: 1440, height: 860)
  for size in [t.size, NSSize(width: 1, height: 8000), NSSize(width: 7000, height: 7)] {
    let box = ScreenShot.frame(for: size, on: bounds)
    precondition(
      box.maxX == bounds.maxX - 12 && box.minY == bounds.minY + 10 && bounds.contains(box))
  }
  var timer = ThumbnailClock()
  timer.reset(1, paused: false)
  precondition(!timer.due(5.90))
  timer.hold(5)
  precondition(!timer.due(110))
  timer.resume(130)
  precondition(!timer.due(130.9) && timer.due(131.01))
  timer.reset(175, paused: true)
  timer.resume(211)
  precondition(!timer.due(215.99) && timer.due(216.1))
  let mark = InkMark(
    tool: .mask, color: .red, points: [CGPoint(x: 0.12, y: 0.12), CGPoint(x: 0.42, y: 0.41)],
    thickness: 0.01)
  precondition(InkMark.export(png, marks: []) == png)
  let result = InkMark.export(png, marks: [mark])!
  let rep = NSBitmapImageRep(data: result)!
  precondition(rep.pixelsWide == bitmap.width && rep.pixelsHigh == bitmap.height)
  precondition(!ScreenShot.isCapture(result))
  let covered = rep.colorAt(x: rep.pixelsWide / 4, y: rep.pixelsHigh / 4)!.usingColorSpace(.sRGB)!
  precondition(
    covered.alphaComponent > 0.99
      && covered.redComponent + covered.greenComponent + covered.blueComponent < 0.02)
  precondition(
    rep.colorAt(x: rep.pixelsWide / 4, y: 3 * rep.pixelsHigh / 4)!.usingColorSpace(.sRGB)!
      .blueComponent > 0.1)
  for tool in InkTool.allCases {
    var m = mark
    m.tool = tool
    let rendered = InkMark.export(png, marks: [m])
    precondition(rendered != nil && rendered != png)
  }
  try result.write(to: directory.appendingPathComponent("omc-mask.png"))
  let promise = PNGPromise(png, when: Date())
  let board = NSPasteboard.withUniqueName()
  defer { board.releaseGlobally() }
  let types = promise.writableTypes(for: board)
  precondition(types.contains(.png) && types.contains(.tiff))
  precondition((promise.pasteboardPropertyList(forType: .png) as? Data) == png)
  let dragFile = directory.appendingPathComponent("qa-drop-\(UUID().uuidString).png")
  var completed = false
  promise.filePromiseProvider(promise, writePromiseTo: dragFile) { error in
    completed = (error == nil)
  }
  let saved = try Data(contentsOf: dragFile)
  precondition(completed && saved == png)
  try FileManager.default.removeItem(at: dragFile)
  print(
    "PASS screenshot EXIF, ordinary image excluded, geometry, 5s timer + pause/resume, four markup tools, original dimensions, file promise round trip"
  )

  let folder = directory.appendingPathComponent("qa-drag-\(UUID())", isDirectory: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let now = Date()
  let transfer = try ScreenshotDrag(png, when: now, directory: folder)
  let cancelled = try ScreenshotDrag(png, when: now, directory: folder)
  precondition(transfer.url != cancelled.url)
  cancelled.finish(accepted: false)
  precondition(!FileManager.default.fileExists(atPath: cancelled.url.path))
  board.clearContents()
  precondition(board.writeObjects([transfer]) && board.pasteboardItems?.count == 1)
  let files =
    board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
  precondition(files?.count == 1 && files?.first?.pathExtension == "png")
  precondition(board.data(forType: .png) == png && board.data(forType: .tiff) != nil)
  transfer.finish(accepted: true)
  let dropped = try Data(contentsOf: files![0])
  precondition(dropped == png)
  let attrs = try FileManager.default.attributesOfItem(atPath: transfer.url.path)
  precondition((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
  ScreenshotDrag.resumeCleanup(
    in: folder, now: now.addingTimeInterval(ScreenshotDrag.lifetime + 60))
  precondition(!FileManager.default.fileExists(atPath: transfer.url.path))
  print(
    "PASS one readable file URL, original PNG bytes, TIFF, private mode, cancellation and expiry")

  var cursor = NSPoint(x: -99999, y: -99999)
  let panel = ScreenshotShelf(demo, pointer: { cursor })
  panel.drag(true)
  let queued = demo.items.filter { $0.image }
  for card in queued { panel.show(card) }
  precondition(panel.cards.isEmpty)
  panel.drag(false)
  precondition(panel.cards.map { $0.clip.id } == queued.reversed().map { $0.id })
  panel.dismiss(animated: false)
  print("PASS queued screenshots survive a drag in order")
  let oldKey = NSApp.keyWindow
  let group = Array(demo.items.filter { $0.image }.prefix(3))
  for card in group { panel.show(card) }
  precondition(
    panel.visible && oldKey === NSApp.keyWindow && panel.cards.count == 3
      && panel.first?.id == group[2].id)
  panel.rotate(2)
  precondition(panel.first?.id == group[0].id)
  panel.pinShot()
  precondition(demo.items.contains { $0.id == group[0].id && $0.pinned })
  let remove = panel.makeMenu().item(withTitle: tr(.removeFavorite))
  precondition(remove?.submenu?.item(withTitle: tr(.confirmRemove)) != nil)
  panel.starShot()
  precondition(demo.items.contains { $0.id == group[0].id && !$0.starred })
  let menu = panel.makeMenu()
  precondition(menu.items.contains { $0.title == tr(.saveAs) })
  precondition(menu.item(withTitle: tr(.addFavorite)) != nil)
  precondition(menu.item(withTitle: tr(.unpin)) != nil)
  let face = NSApp.windows.first { $0.identifier?.rawValue == "OMCScreenshotThumbnail" }!
    .contentView!
  func shot(_ name: String) throws {
    face.layoutSubtreeIfNeeded()
    let raster = face.bitmapImageRepForCachingDisplay(in: face.bounds)!
    face.cacheDisplay(in: face.bounds, to: raster)
    try raster.representation(using: .png, properties: [:])!.write(
      to: directory.appendingPathComponent(name + ".png"))
  }
  panel.hover(true)
  try shot("shot-stack")
  panel.removeFront()
  panel.removeFront()
  precondition(panel.cards.count == 1)
  precondition(panel.makeMenu().item(withTitle: tr(.removeFavorite)) != nil)
  panel.hover(false)
  try shot("shot-single")
  var copied: Clip?
  panel.onCopy = { c in copied = c }
  let selected = panel.first!
  panel.copyShot()
  precondition(copied?.id == selected.id)
  panel.dismiss(animated: false)
  precondition(!panel.visible)
  panel.show(group[0])
  panel.prune([])
  precondition(!panel.visible)
  panel.show(group[1])
  let panelWindow = face.window!
  let center = NSPoint(x: face.bounds.midX, y: face.bounds.midY)
  for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
    let event = NSEvent.mouseEvent(
      with: type, location: center, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panelWindow.windowNumber,
      context: nil, eventNumber: 33, clickCount: 1, pressure: 1)!
    if type == .leftMouseDown { face.mouseDown(with: event) } else { face.mouseUp(with: event) }
  }
  let editor = panel.editor!
  precondition(!panel.visible && editor.title == tr(.screenshot))
  if let v = editor.contentView {
    v.layoutSubtreeIfNeeded()
    let bitmap = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: directory.appendingPathComponent("shot-editor.png"))
  }
  editor.close()
  precondition(panel.editor == nil)
  print("PASS mouse-down/up to editor, full-size preview, close")
  if CommandLine.arguments.contains("--timed-thumbnail-test") {
    panel.show(group[0])
    cursor = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
    RunLoop.main.run(until: Date().addingTimeInterval(5.6))
    precondition(panel.visible && panel.showControls)
    cursor = NSPoint(x: -99999, y: -99999)
    RunLoop.main.run(until: Date().addingTimeInterval(5.7))
    precondition(!panel.visible)
    print("PASS live panel 5.6s simulated hover, resume on exit, timed dismissal")
  }
  print("PASS non-key thumbnail, three-shot order, pin/star, copy, close, clear")
}
