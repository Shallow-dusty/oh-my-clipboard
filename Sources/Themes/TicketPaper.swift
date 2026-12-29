import AppKit
import ImageIO
import SwiftUI

extension Color {
  init(rgb value: Int) {
    self.init(
      .sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
      blue: Double(value & 255) / 255)
  }
}
enum Nature {
  case picture, link, command
  case color(Int)
  case note, document
  var name: String {
    switch self {
    case .picture: return "图片"
    case .link: return "网址"
    case .command: return "代码"
    case .color: return "色值"
    case .note: return "文字"
    case .document: return "多行文本"
    }
  }
  var glyph: String {
    switch self {
    case .picture: return "photo.on.rectangle.angled"
    case .link: return "link"
    case .command: return "chevron.left.forwardslash.chevron.right"
    case .color: return "eyedropper"
    case .note: return "textformat"
    case .document: return "doc.plaintext"
    }
  }
  var isColor: Bool {
    if case .color = self { return true }
    return false
  }
  var paper: Color {
    switch self {
    case .picture: return Color(rgb: 0xfff7ed)
    case .link: return Color(rgb: 0xafdaff)
    case .command: return Color(rgb: 0xffba83)
    case .color(let hex): return Color(rgb: hex)
    case .note: return Color(rgb: 0xd6ccfa)
    case .document: return Color(rgb: 0xd3e8a4)
    }
  }
  var ink: Color {
    switch self {
    case .link: return Color(rgb: 0x174068)
    case .command: return Color(rgb: 0x602806)
    case .note: return Color(rgb: 0x342764)
    case .document: return Color(rgb: 0x2f461b)
    case .picture: return Color(rgb: 0x352921)
    case .color(let value):
      let q = [16, 8, 0].map { Double((value >> $0) & 255) / 255 }.map {
        $0 < 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * q[0] + 0.7152 * q[1] + 0.0722 * q[2] > 0.18 ? .black : .white
    }
  }
}
extension Clip {
  var nature: Nature {
    if image { return .picture }
    let trimmed = String(text.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("#"), [4, 7].contains(trimmed.count),
      trimmed.dropFirst().allSatisfy({ $0.isHexDigit })
    {
      let body =
        trimmed.count == 4
        ? trimmed.dropFirst().map { String(repeating: String($0), count: 2) }.joined()
        : String(trimmed.dropFirst())
      if let value = Int(body, radix: 16) { return .color(value) }
    }
    if trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") { return .link }
    if ["Ghostty", "终端", "iTerm2", "Terminal", "Xcode", "Cursor", "Visual Studio Code", "VS Code"]
      .contains(origin)
      || [
        "git ", "ls ", "pnpm ", "cargo ", "swift ", "npm ", "python ", "$ ", "docker ", "brew ",
        "cd ",
      ].contains(where: { trimmed.hasPrefix($0) })
    {
      return .command
    }
    return text.contains("\n") ? .document : .note
  }
  var short: String {
    if let alias, !alias.isEmpty { return alias }
    if case .link = nature, let url = URL(string: String(text.prefix(500))), let host = url.host {
      let path = url.path == "/" ? "" : url.path.removingPercentEncoding ?? url.path
      return host + path
    }
    return title
  }
  var wrapped: String {
    if case .link = nature, alias == nil {
      return short.replacingOccurrences(of: ".", with: ".\u{200B}").replacingOccurrences(
        of: "/", with: "/\u{200B}")
    }
    return short
  }
  func relative(_ now: Date) -> String {
    let n = max(0, Int(now.timeIntervalSince(when)))
    if n < 60 { return "刚刚" }
    if n < 3600 { return String(n / 60) + " 分钟前" }
    if n < 86400 { return String(n / 3600) + " 小时前" }
    if n < 604800 { return String(n / 86400) + " 天前" }
    let c = Calendar.current.dateComponents([.year, .month, .day], from: when)
    let prefix =
      Calendar.current.component(.year, from: now) == c.year ? "" : String(c.year ?? 0) + " 年 "
    return prefix + String(c.month ?? 0) + " 月 " + String(c.day ?? 0) + " 日"
  }
  var symbol: String {
    switch origin {
    case "截图", "截屏": return "viewfinder"
    case "Safari": return "safari"
    case "Ghostty", "终端", "Terminal": return "terminal"
    case "Xcode": return "hammer"
    case "Pages": return "doc.text"
    case "备忘录", "Notes": return "note.text"
    default: return nature.glyph
    }
  }
  var textFont: Font.Design {
    if case .command = nature { return .monospaced }
    if case .color = nature { return .monospaced }
    return .default
  }
}
@MainActor final class Thumbnails {
  static let shared = Thumbnails()
  private let cache = NSCache<NSString, NSImage>()
  init() {
    cache.countLimit = 110
    cache.totalCostLimit = 34 * 1024 * 1024
  }
  func image(_ c: Clip, pixels: Int) -> NSImage? {
    guard let data = c.png else { return nil }
    let key = (c.id.uuidString + "-" + String(pixels)) as NSString
    if let old = cache.object(forKey: key) { return old }
    guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let opt: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opt as CFDictionary) else {
      return nil
    }
    let ns = NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
    cache.setObject(ns, forKey: key, cost: thumb.bytesPerRow * thumb.height)
    return ns
  }
  func purge() { cache.removeAllObjects() }
}
struct PaperShape: Shape {
  var tab: CGFloat = 30
  var radius: CGFloat = 12
  func path(in r: CGRect) -> Path {
    let d = min(radius, min(r.width / 3, r.height / 4))
    let y = r.maxY - tab
    let punch: CGFloat = 3.8
    var p = Path()
    p.move(to: CGPoint(x: r.minX + d, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - d, y: r.minY))
    p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + d), control: CGPoint(x: r.maxX, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX, y: y - punch))
    p.addArc(
      center: CGPoint(x: r.maxX, y: y), radius: punch, startAngle: .degrees(-90),
      endAngle: .degrees(-270), clockwise: true)
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - d))
    p.addQuadCurve(to: CGPoint(x: r.maxX - d, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX + d, y: r.maxY))
    p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - d), control: CGPoint(x: r.minX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: y + punch))
    p.addArc(
      center: CGPoint(x: r.minX, y: y), radius: punch, startAngle: .degrees(90),
      endAngle: .degrees(-90), clockwise: true)
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + d))
    p.addQuadCurve(to: CGPoint(x: r.minX + d, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
    p.closeSubpath()
    return p
  }
}
struct PaperFibers: View {
  var body: some View {
    Canvas { g, s in
      var seed: UInt32 = 372107
      func rand() -> CGFloat {
        seed = 1_664_525 &* seed &+ 1_013_904_223
        return CGFloat(seed) / CGFloat(UInt32.max)
      }
      // Subtle paper flecks. Render once per shape, independent of the pasteboard.
      for value in [Color.white.opacity(0.23), Color.black.opacity(0.07)] {
        var flecks = Path()
        for _ in 0..<Int(s.width * s.height / 41) {
          flecks.addRect(
            CGRect(
              x: rand() * s.width, y: rand() * s.height, width: 0.38 + rand() * 0.54, height: 0.42))
        }
        g.fill(flecks, with: .color(value))
      }
    }.accessibilityHidden(true)
  }
}
struct Etching: View {
  let ink: Color
  var body: some View {
    Canvas { g, s in
      // Fine guilloche linework fades out before the text.
      for i in 0...14 {
        let v = CGFloat(i)
        var p = Path()
        p.move(to: CGPoint(x: s.width - 18 + v * 1.45, y: -4))
        p.addCurve(
          to: CGPoint(x: s.width + 4, y: s.height - 12 + v * 1.5),
          control1: CGPoint(x: s.width - 45 + v * 2.05, y: s.height * 0.36),
          control2: CGPoint(x: s.width - 25 + v * 1.61, y: s.height * 0.87))
        g.stroke(p, with: .color(ink.opacity(0.13)), lineWidth: 0.55)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct ClipThumbnail: View {
  let clip: Clip
  var body: some View {
    let k = clip.nature
    if clip.image, let thumb = Thumbnails.shared.image(clip, pixels: 148) {
      ZStack {
        RoundedRectangle(cornerRadius: 6).fill(.white).shadow(
          color: .black.opacity(0.13), radius: 1.5, y: 0.5)
        Image(nsImage: thumb).resizable().scaledToFill().frame(width: 36, height: 29).clipShape(
          RoundedRectangle(cornerRadius: 4))
      }.frame(width: 40, height: 33).rotationEffect(.degrees(-4))
    } else if case .color = k {
      ZStack {
        Circle().fill(k.paper).shadow(color: .black.opacity(0.1), radius: 1, y: 1)
        Circle().fill(
          LinearGradient(
            colors: [.white.opacity(0.34), .clear, .black.opacity(0.12)], startPoint: .topLeading,
            endPoint: .bottomTrailing))
        Circle().strokeBorder(.black.opacity(0.075))
      }.frame(width: 31, height: 31)
    } else {
      RoundedRectangle(cornerRadius: 11, style: .continuous).fill(k.paper.gradient)
        .overlay(
          Image(systemName: clip.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(
            k.ink)
        )
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.black.opacity(0.045))).frame(
          width: 35, height: 35)
    }
  }
}
struct PressPaper: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduce
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed && !reduce ? 0.956 : 1)
      .brightness(configuration.isPressed ? -0.035 : 0)
      .animation(
        reduce ? nil : .spring(duration: 0.25, bounce: 0.23), value: configuration.isPressed)
  }
}

struct Ticket: View {
  let clip: Clip
  let index: Int
  let selected: Bool
  var large = false
  var reel = false
  var body: some View {
    let k = clip.nature
    let h: CGFloat = large ? (reel ? 207 : 152) : 95
    let b: CGFloat = large ? 32 : 27
    let shape = PaperShape(tab: b, radius: large ? 17 : 13)
    VStack(spacing: 0) {
      ZStack(alignment: .topLeading) {
        if clip.image, let pic = Thumbnails.shared.image(clip, pixels: large ? 520 : 320) {
          GeometryReader { bounds in
            let ratio = pic.size.width / max(1, pic.size.height)
            let fitted = ratio / (bounds.size.width / max(1, bounds.size.height))
            let whole = reel || fitted < 0.68 || fitted > 1.43
            ZStack {
              Color(rgb: 0x232328)
              if whole {
                Image(nsImage: pic).resizable().scaledToFill()
                  .frame(width: bounds.size.width, height: bounds.size.height).blur(radius: 11)
                  .opacity(0.5)
              }
              Image(nsImage: pic).resizable().aspectRatio(contentMode: whole ? .fit : .fill)
                .frame(width: bounds.size.width, height: bounds.size.height).clipped()
            }.frame(width: bounds.size.width, height: bounds.size.height).clipped()
          }
          if clip.pinned || clip.starred {
            Image(systemName: clip.pinned ? "pin.fill" : "star.fill").font(
              .system(size: 10, weight: .bold)
            )
            .foregroundStyle(.white).padding(5).background(.black.opacity(0.48), in: Circle())
            .padding(7)
          }
        } else {
          Etching(ink: k.ink)
          VStack(alignment: .leading, spacing: large ? 10 : 5) {
            HStack(spacing: 5) {
              Image(systemName: clip.symbol).symbolRenderingMode(.monochrome).foregroundStyle(k.ink)
              if large { Text(k.name).lineLimit(1) }
              Spacer(minLength: 0)
              if clip.pinned { Image(systemName: "pin.fill").rotationEffect(.degrees(22)) }
              if clip.starred { Image(systemName: "star.fill") }
            }.font(.system(size: large ? 12 : 10, weight: .semibold)).opacity(0.82)
            Text(clip.wrapped).font(
              .system(size: large ? 15 : 12.5, weight: .semibold, design: clip.textFont)
            ).lineLimit(large ? (reel ? 7 : 4) : 2).lineSpacing(1.4).minimumScaleFactor(
              large ? 0.86 : 0.84
            ).fixedSize(horizontal: false, vertical: false)
              .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
          }.padding(.horizontal, large ? 14 : 11).padding(.top, large ? 14 : 9).padding(.bottom, 5)
        }
      }.frame(maxWidth: .infinity).frame(height: h - b).clipped()
      HStack(spacing: 6) {
        Text(clip.alias ?? clip.origin).font(.system(size: large ? 12 : 10.5, weight: .medium))
          .lineLimit(1)
        Spacer(minLength: 1)
        if index < 9 {
          Text("⌘" + String(index + 1)).font(
            .system(size: large ? 12 : 10.5, weight: .medium, design: .rounded)
          ).monospacedDigit()
        }
      }.padding(.horizontal, large ? 14 : 11).frame(height: b)
        .overlay(alignment: .top) {
          GeometryReader { g in
            Path { path in
              path.move(to: CGPoint(x: 8, y: 0))
              path.addLine(to: CGPoint(x: g.size.width - 8, y: 0))
            }.stroke(k.ink.opacity(0.4), style: StrokeStyle(lineWidth: 0.85, dash: [2, 2.4]))
          }.frame(height: 1)
        }
    }.frame(maxWidth: .infinity).frame(height: h)
      .foregroundStyle(k.ink)
      .background(k.paper)
      .overlay {
        if !k.isColor {
          LinearGradient(
            colors: [.white.opacity(0.17), .clear, .black.opacity(0.053)], startPoint: .topLeading,
            endPoint: .bottomTrailing
          ).allowsHitTesting(false)
          if !clip.image { PaperFibers().allowsHitTesting(false) }
        }
      }
      .clipShape(shape)
      .overlay(shape.stroke(.white.opacity(0.39), lineWidth: 0.75))
      .overlay(
        shape.stroke(selected ? Color.primary.opacity(0.82) : .clear, lineWidth: 1.6).padding(-2.4)
      )
      .contentShape(shape)
      .shadow(
        color: .black.opacity(selected ? 0.22 : 0.13), radius: selected ? 6 : 2.5,
        y: selected ? 4 : 1.5)
  }
}

/// A long, single ticket puts one fixed item over one row instead of reserving three slots.
struct SingleTicket: View {
  let c: Clip
  let selected: Bool
  var body: some View {
    let k = c.nature
    HStack(spacing: 12) {
      if let thumb = Thumbnails.shared.image(c, pixels: 264) {
        Image(nsImage: thumb).resizable().scaledToFill().frame(width: 89, height: 46)
          .clipShape(RoundedRectangle(cornerRadius: 6))
          .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.36)))
      } else {
        Image(systemName: c.symbol).font(.system(size: 19, weight: .medium)).symbolRenderingMode(
          .monochrome
        )
        .foregroundStyle(k.ink)
        .frame(width: 36, height: 36).background(
          k.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(c.short).font(.system(size: 14.5, weight: .semibold, design: c.textFont)).lineLimit(1)
          .truncationMode(.middle)
        HStack(spacing: 6) {
          Text(c.origin).lineLimit(1)
          if !c.folders.isEmpty { Text("· " + c.folders.joined(separator: " / ")).lineLimit(1) }
          if c.starred { Image(systemName: "star.fill").font(.system(size: 10)) }
        }.font(.system(size: 11, weight: .medium)).opacity(0.85)
      }.frame(maxWidth: .infinity, alignment: .leading)
      VStack(spacing: 6) {
        Image(systemName: "pin.fill").rotationEffect(.degrees(21)).font(.system(size: 12))
        Text("⌘1").font(.system(size: 11, weight: .semibold, design: .rounded))
      }.frame(width: 50, height: 59)
    }.padding(.leading, 12).padding(.trailing, 4).frame(maxWidth: .infinity).frame(height: 62)
      .foregroundStyle(k.ink)
      .background(k.paper)
      .background(alignment: .trailing) { Etching(ink: k.ink).frame(width: 85) }
      .overlay {
        if !k.isColor {
          PaperFibers().allowsHitTesting(false)
          Etching(ink: k.ink).padding(.trailing, 48)
          LinearGradient(
            colors: [.white.opacity(0.12), .clear, .black.opacity(0.035)], startPoint: .topLeading,
            endPoint: .bottomTrailing
          ).allowsHitTesting(false)
        }
      }
      .overlay {
        GeometryReader { g in
          Path { p in
            p.move(to: CGPoint(x: g.size.width - 55, y: 6))
            p.addLine(to: CGPoint(x: g.size.width - 55, y: 56))
          }.stroke(k.ink.opacity(0.4), style: StrokeStyle(lineWidth: 0.85, dash: [2.5, 2.5]))
        }
      }
      .clipShape(Receipt())
      .overlay(Receipt().stroke(.white.opacity(0.53), lineWidth: 0.8))
      .overlay(
        Receipt().stroke(selected ? Color.primary.opacity(0.76) : .clear, lineWidth: 1.4).padding(
          -2.4)
      )
      .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
  }
  struct Receipt: Shape {
    func path(in rect: CGRect) -> Path {
      let top = rect.minY
      let x = rect.maxX - 55
      let end = rect.maxY
      var p = Path()
      p.move(to: .init(x: rect.minX + 13, y: top))
      p.addLine(to: .init(x: x - 4, y: top))
      p.addArc(
        center: .init(x: x, y: top), radius: 4, startAngle: .degrees(180), endAngle: .degrees(0),
        clockwise: true)
      p.addLine(to: .init(x: rect.maxX - 13, y: top))
      p.addQuadCurve(to: .init(x: rect.maxX, y: top + 13), control: .init(x: rect.maxX, y: top))
      p.addLine(to: .init(x: rect.maxX, y: end - 13))
      p.addQuadCurve(to: .init(x: rect.maxX - 13, y: end), control: .init(x: rect.maxX, y: end))
      p.addLine(to: .init(x: x + 4, y: end))
      p.addArc(
        center: .init(x: x, y: end), radius: 4, startAngle: .degrees(0), endAngle: .degrees(-180),
        clockwise: true)
      p.addLine(to: .init(x: rect.minX + 13, y: end))
      p.addQuadCurve(to: .init(x: rect.minX, y: end - 13), control: .init(x: rect.minX, y: end))
      p.addLine(to: .init(x: rect.minX, y: top + 13))
      p.addQuadCurve(to: .init(x: rect.minX + 13, y: top), control: .init(x: rect.minX, y: top))
      p.closeSubpath()
      return p
    }
  }
}
