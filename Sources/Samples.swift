import AppKit

@MainActor extension Shelf {
  static func sandbox() -> Shelf {
    let s = Shelf(
      FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("examples.plist"))
    s.sample = true
    s.resetSamples()
    return s
  }

  func resetSamples() {
    guard sample else { return }
    let shots = [0, 1, 2].map(makeArtwork)
    items = [
      Clip(
        bundleID: "com.apple.mobilenotes", text: "山顶集合，日落前半小时出发。", origin: "备忘录", starred: true,
        pinned: true, folders: ["旅行"]),
      Clip(
        bundleID: "com.apple.Safari", text: "https://developer.apple.com/design/",
        alias: "Apple Design Resources", origin: "Safari", starred: true, pinned: true,
        folders: ["设计"]),
      Clip(png: shots[0], alias: "海岸线", origin: "截屏", starred: true, folders: ["旅行", "设计"]),
      Clip(bundleID: "com.apple.Terminal", text: "git log --oneline -8", origin: "终端"),
      Clip(text: "#628CFA", origin: "数码测色计", starred: true, folders: ["设计"]),
      Clip(
        bundleID: "com.apple.Maps", text: "日本 · 神奈川县镰仓市七里滨", origin: "地图", starred: true,
        folders: ["旅行"]),
      Clip(png: shots[1], alias: "晚霞", origin: "截屏", starred: true, folders: ["旅行"]),
      Clip(bundleID: "com.apple.mail", text: "周五下午 3 点，带上新一版交互稿。", origin: "邮件"),
      Clip(png: shots[2], alias: "群山", origin: "截屏", starred: true, folders: ["旅行"]),
      Clip(
        bundleID: "com.apple.dt.Xcode", text: "let inset = bounds.insetBy(dx: 12, dy: 12)",
        origin: "Xcode", starred: true, folders: ["开发"]),
      Clip(
        bundleID: "com.apple.Safari", text: "https://swift.org", origin: "Safari", starred: true,
        folders: ["开发"]),
    ]
    for i in items.indices {
      items[i].when = Date().addingTimeInterval(
        -Double([7500, 5400, 5, 85, 210, 328, 456, 798, 1000, 3150, 7200][i]))
    }
    selected = items.first?.id
    query = ""
    scope = "最近"
    style = .list
  }
}
// Original vector landscapes used only by the in-memory tour.
private func makeArtwork(_ n: Int) -> Data {
  let size = NSSize(width: 640, height: 400)
  let paper = NSImage(size: size)
  paper.lockFocus()
  let colors: [[UInt32]] = [
    [0x99efff, 0x0976ed, 0x0060bc, 0x094a81, 0xffeda7],
    [0xffbc6d, 0xf47897, 0x923667, 0x511d57, 0xfff6bc],
    [0xc5fff0, 0x42b797, 0x125459, 0x0d3637, 0xfaffef],
  ]
  func ink(_ i: Int) -> NSColor {
    let v = colors[n][i]
    return NSColor(
      srgbRed: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255,
      blue: CGFloat(v & 255) / 255, alpha: 1)
  }
  NSGradient(starting: ink(0), ending: ink(1))!.draw(
    in: NSRect(origin: .zero, size: size), angle: 90)
  ink(4).setFill()
  NSBezierPath(ovalIn: NSRect(x: [407, 210, 325][n], y: 154, width: 126, height: 126)).fill()
  for i in 0...4 {
    let shape = NSBezierPath()
    shape.move(to: .zero)
    for x in 0...640 {
      let t = Double(x) / 640
      let y =
        172 - Double(i) * 33 + sin(t * 7 + Double(n + i)) * 32 + cos(t * 14 + Double(i)) * 12
        + (i == 0 ? 14 : 0)
      shape.line(to: NSPoint(x: Double(x), y: y))
    }
    shape.line(to: NSPoint(x: 640, y: 0))
    shape.close()
    ink(2).blended(withFraction: Double(i) / 4, of: ink(3))!.setFill()
    shape.fill()
    if i == 0 && n != 2 {
      NSGradient(starting: ink(1), ending: ink(0))!.draw(
        in: NSRect(x: 0, y: 0, width: 640, height: 137), angle: 90)
      for j in 0..<14 {
        ink(4).withAlphaComponent(0.75 - Double(j) * 0.04).setFill()
        NSBezierPath(
          roundedRect: NSRect(
            x: Double([470, 273, 388][n]) - Double(j % 4) * 16 - 16, y: 130 - Double(j) * 8,
            width: 40 + Double(j % 3) * 19, height: 3), xRadius: 2, yRadius: 2
        ).fill()
      }
    }
  }
  paper.unlockFocus()
  return NSBitmapImageRep(data: paper.tiffRepresentation!)!.representation(
    using: .png, properties: [:])!
}
