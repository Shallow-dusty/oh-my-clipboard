import AppKit
import SwiftUI

@MainActor func verify(_ out: URL) throws {
  try verifyLocalization()
  try verifyGroups(out)
  try verifyAudit(out)
  try verifyPanelControls(out)
  try verifyScreenshots(out)
  let tour = Shelf.sandbox()
  tour.filter("图片")
  tour.switchTo(.film)
  let coast = tour.selected
  tour.switchTo(.board)
  precondition(tour.dial[1]?.id == coast && tour.selected == coast)
  tour.move(3)
  precondition(tour.selected == tour.dial[4]?.id)
  tour.switchTo(.list)
  precondition(tour.scope == "图片" && tour.found.count == 4)
  precondition(tour.createGroup("预览", adding: coast!))
  precondition(!FileManager.default.fileExists(atPath: tour.file.path))
  print("PASS sample isolation and image filter across views")
  precondition(Shelf.piTitle("π - example"))
  precondition(Shelf.piTitle("pi - work - repo"))
  for title: String? in [nil, "", "zsh", "example · pi", "python", "π - "] {
    precondition(!Shelf.piTitle(title))
  }
  let themes = Shelf.sandbox()
  let original = themes.items.map(\.id)
  for theme in PasteTheme.allCases {
    themes.chooseTheme(theme)
    for (style, layout) in [
      (ClipStyle.list, BoardLayout.grid), (.film, .grid), (.board, .grid), (.board, .wheel),
    ] {
      themes.switchTo(style)
      themes.boardLayout = layout
      themes.filter(style == .film ? "图片" : style == .board ? "收藏" : "最近")
      let rect = NSRect(origin: .zero, size: style.size)
      let host = NSHostingView(
        rootView: OhMyClipboardRoot(shelf: themes)
          .environment(\.colorScheme, .light)
          .background(Color(white: 0.953), in: RoundedRectangle(cornerRadius: 20)))
      let w = NSPanel(
        contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      w.isReleasedWhenClosed = false
      w.alphaValue = 0
      w.ignoresMouseEvents = true
      w.setFrameOrigin(NSPoint(x: -22000, y: -22000))
      w.contentView = host
      host.frame = rect
      w.orderBack(nil)
      defer {
        w.orderOut(nil)
        w.close()
      }
      w.displayIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.65))
      host.layoutSubtreeIfNeeded()
      precondition(host.bounds.width == rect.width && host.bounds.height == rect.height)
      precondition(themes.items.map(\.id) == original)
      var id: UUID?
      themes.onPaste = { clip, _ in id = clip.id }
      themes.pick(0)
      precondition(id == original[style == .film ? 1 : 0])
      if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
        host.cacheDisplay(in: host.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(
          to: out.appendingPathComponent(
            "theme-\(theme.rawValue)-\(layout == .wheel ? 3 : style.rawValue).png"))
      }
    }
  }
  print("PASS three appearances × four shared layouts, shared history and Pi window routing")
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let path = dir.appendingPathComponent("test.plist")
  let pb = NSPasteboard.withUniqueName()
  defer { pb.releaseGlobally() }
  let s = Shelf(path)
  precondition(s.paused && s.items.isEmpty)
  let text = Clip(text: "git diff --stat", origin: "Ghostty")
  precondition(text.put(pb))
  precondition(Clip.read(pb, from: "Example", bundle: "com.1password.1password") == nil)
  precondition(Clip.read(pb, from: "Ghostty", bundle: "com.mitchellh.ghostty")?.text == text.text)
  pb.setString("1", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
  precondition(Clip.read(pb, from: "Example", bundle: "test") == nil)
  s.record(text)
  s.record(text)
  precondition(s.items.count == 1)
  s.edit(text.id) { $0.pinned = true }
  for i in 1...105 { s.record(Clip(text: "local test \(i)", origin: "QA")) }
  precondition(s.items.count == 101 && s.found.first?.id == text.id)
  s.change { $0.removeAll { !$0.kept } }
  let img = NSImage(size: NSSize(width: 340, height: 170))
  img.lockFocus()
  NSColor(calibratedRed: 0.12, green: 0.17, blue: 0.63, alpha: 1).setFill()
  NSBezierPath(rect: NSRect(x: 0, y: 0, width: 340, height: 170)).fill()
  for i in 0...60 {
    let x = CGFloat(i)
    NSColor(calibratedRed: 0.75, green: 0.83, blue: 1, alpha: 0.6).setStroke()
    let curve = NSBezierPath()
    curve.move(to: NSPoint(x: -2, y: 28 + x))
    curve.curve(
      to: NSPoint(x: 342, y: 75 + x), controlPoint1: NSPoint(x: 150, y: 168 - x),
      controlPoint2: NSPoint(x: 164, y: 18 - x))
    curve.stroke()
  }
  img.unlockFocus()
  let png = NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(
    using: .png, properties: [:])!
  let snap = Clip(png: png, origin: "截屏")
  precondition(snap.put(pb))
  precondition(Clip.read(pb, from: "截屏", bundle: "test")?.png == png)
  s.record(snap)
  precondition(s.createGroup("色彩", adding: snap.id))
  precondition(s.createGroup("插图", adding: snap.id))
  precondition(s.groups.count == 2)
  s.scope = "插图"
  precondition(s.found.count == 1)
  s.scope = "最近"
  s.record(Clip(text: "从运动轨迹里确定采样点，而后逐次复查。", origin: "备忘录"))
  let again = Shelf(path)
  precondition(again.items.count == 2 && again.groups.count == 2)
  s.record(Clip(text: "https://developer.apple.com/design/", origin: "Safari"))
  s.record(Clip(text: "Build complete · 0 errors", origin: "Xcode"))
  s.record(Clip(text: "Δx = v₀ t + ½at²", origin: "Pages"))
  s.record(snap)
  s.selected = snap.id
  s.query = "Xcode"
  precondition(s.found.count == 1)
  s.query = ""
  s.move(-1)
  s.move(1)
  precondition(s.selected == snap.id)
  var chosen: Clip?
  var copied = false
  s.onPaste = { item, only in
    chosen = item
    copied = only
  }
  s.choose()
  precondition(chosen?.png == png && !copied)
  s.choose(true)
  precondition(copied)
  precondition(
    Shelf.pasteKey(
      target: "com.apple.Terminal", image: false, multiline: true, terminalImage: false) == nil)
  precondition(
    Shelf.pasteKey(
      target: "com.mitchellh.ghostty", image: true, multiline: false, terminalImage: false) == nil)
  precondition(
    Shelf.pasteKey(
      target: "com.mitchellh.ghostty", image: true, multiline: false, terminalImage: true)
      == .maskControl)
  precondition(
    Shelf.pasteKey(
      target: "com.apple.TextEdit", image: false, multiline: false, terminalImage: true)
      == .maskCommand)
  s.paused = false
  let wheel = Shelf(dir.appendingPathComponent("reserve.plist"))
  let other = Clip(text: "测试内容", origin: "合成")
  wheel.record(text)
  wheel.record(other)
  wheel.style = .board
  wheel.reserve(text.id, at: 9)
  precondition(wheel.dial[8]?.id == text.id && Shelf(wheel.file).items.first?.dialSlot == 9)
  wheel.reserve(other.id, at: 9)
  precondition(wheel.dial[8]?.id == other.id && wheel.dial[0]?.id == text.id)
  wheel.reserve(text.id, at: 12)
  precondition(wheel.dial[8]?.id == other.id)
  wheel.star(other.id)
  precondition(wheel.dial[8] == nil)
  wheel.reserve(text.id, at: 5)
  for i in 0...14 { wheel.record(Clip(text: "turn \(i)", origin: "QA")) }
  wheel.selected = text.id
  wheel.turnPage(1)
  precondition(wheel.page(in: wheel.dial) == 1)
  var result: UUID?
  wheel.onPaste = { item, _ in result = item.id }
  wheel.pick(0)
  precondition(result == wheel.dial[9]?.id)
  wheel.turnPage(-1)
  wheel.pick(4)
  precondition(result == text.id)
  wheel.record(Clip(text: "#1188FF", origin: "调色板"))
  precondition(wheel.items.first?.colorSample != nil)
  wheel.record(Clip(text: "https://example.test/one", origin: "网页"))
  wheel.filter("链接")
  precondition(wheel.found.count == 1)
  precondition(wheel.writer.flush())
  try FileManager.default.removeItem(at: wheel.file)
  for style in ClipStyle.allCases {
    s.style = style
    let film = style == .film
    let size = style.size
    if style == .board {
      let id = s.items.first(where: { $0.origin == "Xcode" })!.id
      s.nickname = "构建反馈"
      s.name(id)
      let saved = Shelf(path)
      saved.query = "构建反馈"
      precondition(saved.found.count == 1 && saved.found[0].text == "Build complete · 0 errors")
      precondition(s.createGroup("开发", adding: id))
      s.selected = s.found[0].id
      s.move(3)
      precondition(s.selected == s.found[3].id)
      s.move(-3)
      s.pick(1, copy: true)
      precondition(chosen?.id == snap.id && copied)
      s.pick(8)
      precondition(chosen?.id == snap.id)
      s.record(Clip(text: "let story = chapters.last", origin: "Xcode"))
      s.record(Clip(text: "#DA432C", origin: "取色器"))
      s.record(Clip(text: "周四上午十点核对样稿", origin: "提醒事项"))
      s.reserve(snap.id, at: 2)
      s.selected = snap.id
    }
    let view = NSHostingView(rootView: PanelView(shelf: s))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered,
      defer: false)
    window.contentView = view
    window.appearance = NSAppearance(named: film ? .darkAqua : .aqua)
    view.frame = NSRect(origin: .zero, size: size)
    window.displayIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.24))
    view.layoutSubtreeIfNeeded()
    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: bitmap)
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: out.appendingPathComponent(
        style == .board
          ? "quickboard.png" : (film ? "clipboard-film.png" : "clipboard.png")))
  }
  s.scope = "开发"
  precondition(s.found.count == 1 && s.found[0].alias == "构建反馈")
  let id = s.found[0].id
  s.edit(id) {
    $0.starred = false
    $0.alias = nil
    $0.folders = []
  }
  s.change { $0.removeAll { !$0.kept } }
  precondition(s.items.count == 2)
  s.edit(text.id) { $0.pinned = false }
  precondition(Shelf(path).items.count == 1)
  try FileManager.default.removeItem(at: path)
  print(
    "PASS private pasteboard, text/PNG roundtrip, exclusion, dedup, pin, 100 item cap, multiple folders, search, persistence, clear, unpin aliases, board shortcuts and three AppKit layouts"
  )
}
