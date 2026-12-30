import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum InkTool: CaseIterable, Hashable {
  case pen, arrow, box, mask
  @MainActor var label: String {
    switch self {
    case .pen: tr(.pen)
    case .arrow: tr(.arrow)
    case .box: tr(.box)
    case .mask: tr(.mask)
    }
  }
  var icon: String {
    switch self {
    case .pen: return "pencil.tip"
    case .arrow: return "arrow.up.right"
    case .box: return "rectangle"
    case .mask: return "rectangle.fill"
    }
  }
}
struct InkMark {
  var tool: InkTool
  var color: NSColor
  var points: [CGPoint]
  var thickness: CGFloat
  func draw(in ctx: CGContext, size: CGSize) {
    guard let start = points.first, let last = points.last else { return }
    func map(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
    let a = map(start)
    let b = map(last)
    let width = thickness * size.width
    ctx.saveGState()
    defer { ctx.restoreGState() }
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(color.cgColor)
    let rect = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y).standardized
    switch tool {
    case .box: ctx.stroke(rect)
    case .mask:
      ctx.setShouldAntialias(false)
      ctx.setFillColor(NSColor.black.cgColor)
      ctx.fill(rect.integral)
    case .pen:
      if points.count <= 1 {
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(
          in: CGRect(x: a.x - width / 2, y: a.y - width / 2, width: width, height: width))
      } else {
        ctx.addLines(between: points.map(map))
        ctx.strokePath()
      }
    case .arrow:
      let theta = atan2(b.y - a.y, b.x - a.x)
      let len = min(width * 5, hypot(a.x - b.x, a.y - b.y) * 0.48)
      ctx.move(to: a)
      ctx.addLine(to: b)
      for offset in [-0.54, 0.54] {
        ctx.move(to: b)
        ctx.addLine(
          to: CGPoint(x: b.x - len * cos(theta + offset), y: b.y - len * sin(theta + offset)))
      }
      ctx.strokePath()
    }
  }
  static func renderContext(width: Int, height: Int, color: CGColorSpace?) -> CGContext? {
    var spaces: [CGColorSpace] = []
    if let color, color.model == .rgb, !CGColorSpaceUsesExtendedRange(color) {
      spaces.append(color)
    }
    spaces += [CGColorSpace(name: CGColorSpace.displayP3), CGColorSpace(name: CGColorSpace.sRGB)]
      .compactMap { $0 }
    for space in spaces {
      if let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      {
        return ctx
      }
    }
    return nil
  }
  static func export(_ bytes: Data, marks: [InkMark]) -> Data? {
    guard !marks.isEmpty else { return bytes }
    guard let src = CGImageSourceCreateWithData(bytes as CFData, nil),
      Media.dimensions(src) != nil,
      let original = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { return nil }
    let w = original.width
    let h = original.height
    guard w > 0, h > 0, w <= 100_000_000 / h else { return nil }
    guard let ctx = renderContext(width: w, height: h, color: original.colorSpace) else {
      return nil
    }
    let size = CGSize(width: w, height: h)
    ctx.draw(original, in: CGRect(origin: .zero, size: size))
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)
    marks.forEach { $0.draw(in: ctx, size: size) }
    let result = NSMutableData()
    guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithData(result, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
    var info = [String: Any]()
    for k in [kCGImagePropertyDPIWidth as String, kCGImagePropertyDPIHeight as String] {
      info[k] = props?[k]
    }
    CGImageDestinationAddImage(dest, image, info as CFDictionary)
    return CGImageDestinationFinalize(dest) ? result as Data : nil
  }
}
struct ShotEditor: View {
  let image: NSImage
  let raw: Data
  let when: Date
  let save: (Data) -> Void
  let copy: (Data) -> Void
  let edited: (Bool) -> Void
  let cancel: () -> Void
  let done: () -> Void
  @State private var marks: [InkMark] = []
  @State private var draft: InkMark?
  @State private var tool: InkTool = .arrow
  @State private var color: Color = .red
  @State private var zoom = false
  @State private var failure = false
  @State private var feedback = false
  @State private var lastCopiedCount: Int?
  private func compose(_ action: (Data) -> Void) {
    guard let data = InkMark.export(raw, marks: marks) else {
      failure = true
      return
    }
    action(data)
  }
  private func finish() {
    if !marks.isEmpty && lastCopiedCount != marks.count {
      compose { bytes in
        copy(bytes)
        done()
      }
    } else {
      done()
    }
  }
  private func board(_ size: CGSize) -> some View {
    ZStack {
      Image(nsImage: image).resizable().interpolation(.high)
      Canvas { ctx, canvas in
        ctx.withCGContext { cg in
          for m in marks { m.draw(in: cg, size: canvas) }
          draft?.draw(in: cg, size: canvas)
        }
      }
    }.frame(width: size.width, height: size.height).clipped().contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { change in
          func scaled(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: max(0, min(1, pt.x / size.width)), y: max(0, min(1, pt.y / size.height)))
          }
          if draft == nil {
            draft = InkMark(
              tool: tool, color: NSColor(color).usingColorSpace(.sRGB) ?? .systemRed,
              points: [scaled(change.startLocation)], thickness: 3.2 * (zoom ? 2 : 1) / size.width)
          }
          if tool == .pen {
            draft?.points.append(scaled(change.location))
          } else {
            draft?.points = [scaled(change.startLocation), scaled(change.location)]
          }
        }.onEnded { _ in
          if let mark = draft {
            if let a = mark.points.first, let b = mark.points.last,
              mark.tool == .pen || hypot((a.x - b.x) * size.width, (a.y - b.y) * size.height) > 2
            {
              marks.append(mark)
              lastCopiedCount = nil
              feedback = false
            }
          }
          draft = nil
        })
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        Picker(tr(.markup), selection: $tool) {
          ForEach(InkTool.allCases, id: \.self) { t in
            Image(systemName: t.icon).help(t.label).accessibilityLabel(t.label).tag(t)
          }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 152)
        ColorPicker(tr(.color), selection: $color, supportsOpacity: false).labelsHidden().disabled(
          tool == .mask)
        Button {
          if !marks.isEmpty {
            marks.removeLast()
            lastCopiedCount = nil
            feedback = false
          }
        } label: {
          Image(systemName: "arrow.uturn.backward")
        }.keyboardShortcut("z").disabled(marks.isEmpty).help(tr(.undo))
        Button {
          zoom.toggle()
        } label: {
          Image(systemName: zoom ? "minus.magnifyingglass" : "plus.magnifyingglass")
        }.help(zoom ? tr(.fit) : tr(.zoom))
        Spacer()
        Button {
          compose(save)
        } label: {
          Image(systemName: "square.and.arrow.down")
        }.keyboardShortcut("s").help(tr(.saveAs))
        Button {
          compose { data in
            copy(data)
            feedback = true
            lastCopiedCount = marks.count
          }
        } label: {
          Image(systemName: feedback ? "checkmark" : "doc.on.doc")
        }.keyboardShortcut("c").help(tr(.copyImage))
        Button(
          tr(!marks.isEmpty && lastCopiedCount != marks.count ? .finishCopy : .done), action: finish
        ).keyboardShortcut(.defaultAction).buttonStyle(
          .borderedProminent)
      }.padding(.horizontal, 14).frame(height: 52).background(
        Color(nsColor: .windowBackgroundColor))
      Divider()
      GeometryReader { g in
        let ratio = min(
          (g.size.width - 30) / max(1, image.size.width),
          (g.size.height - 30) / max(1, image.size.height))
        let scale = max(0.01, ratio) * (zoom ? 2 : 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        ScrollView([.vertical, .horizontal]) {
          board(size).shadow(color: .black.opacity(0.12), radius: 5, y: 2).padding(15)
            .frame(minWidth: g.size.width, minHeight: g.size.height)
        }
      }.background(Color(nsColor: .underPageBackgroundColor))
    }.frame(minWidth: 510, minHeight: 280)
      .onChange(of: marks.count) { _, count in edited(count > 0 && lastCopiedCount != count) }
      .onChange(of: lastCopiedCount) { _, count in edited(!marks.isEmpty && count != marks.count) }
      .environment(\.locale, Interface.shared.locale)
      .onExitCommand { cancel() }
      .alert(tr(.markupFailed), isPresented: $failure) { Button(tr(.ok), role: .cancel) {} }
  }
}
