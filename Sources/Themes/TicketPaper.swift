import SwiftUI

extension Nature {
  var stock: Color {
    switch self {
    case .note: Color(rgb: 0xE5DAF9)
    case .document: Color(rgb: 0xD9EAC7)
    case .picture: Color(rgb: 0xFBE1C5)
    case .link: Color(rgb: 0xCCE4F7)
    case .command: Color(rgb: 0xC9E8DE)
    case .color: Color(rgb: 0xF6D6D6)
    }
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

// The perforation falls between content and controls in the shared layout.
// All drawing is confined to the background so row and shortcut targets stay fixed.
struct TicketTile: View {
  let nature: Nature
  let selected: Bool
  let row: Bool
  let film: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  var body: some View {
    let ink = Color(rgb: 0x5C452E)
    Canvas { context, size in
      let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1.2, dy: row ? 1.5 : 1)
      let radius: CGFloat = film ? 6 : 9
      var shape = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
      var seam = Path()
      if row {
        let x = size.width - 91
        let r: CGFloat = 3.5
        // The cutouts and the perforation align with the trailing shortcut column.
        let y1 = rect.minY
        let y2 = rect.maxY
        var stamp = Path()
        stamp.move(to: CGPoint(x: rect.minX + radius, y: y1))
        stamp.addLine(to: CGPoint(x: x - r, y: y1))
        stamp.addArc(
          center: CGPoint(x: x, y: y1), radius: r, startAngle: .degrees(180), endAngle: .degrees(0),
          clockwise: true)
        stamp.addLine(to: CGPoint(x: rect.maxX - radius, y: y1))
        stamp.addQuadCurve(
          to: CGPoint(x: rect.maxX, y: y1 + radius), control: CGPoint(x: rect.maxX, y: y1))
        stamp.addLine(to: CGPoint(x: rect.maxX, y: y2 - radius))
        stamp.addQuadCurve(
          to: CGPoint(x: rect.maxX - radius, y: y2), control: CGPoint(x: rect.maxX, y: y2))
        stamp.addLine(to: CGPoint(x: x + r, y: y2))
        stamp.addArc(
          center: CGPoint(x: x, y: y2), radius: r, startAngle: .degrees(0),
          endAngle: .degrees(-180), clockwise: true)
        stamp.addLine(to: CGPoint(x: rect.minX + radius, y: y2))
        stamp.addQuadCurve(
          to: CGPoint(x: rect.minX, y: y2 - radius), control: CGPoint(x: rect.minX, y: y2))
        stamp.addLine(to: CGPoint(x: rect.minX, y: y1 + radius))
        stamp.addQuadCurve(
          to: CGPoint(x: rect.minX + radius, y: y1), control: CGPoint(x: rect.minX, y: y1))
        stamp.closeSubpath()
        shape = stamp
        seam.move(to: CGPoint(x: x, y: y1 + r))
        seam.addLine(to: CGPoint(x: x, y: y2 - r))
      } else if !film {
        seam.move(to: CGPoint(x: 6, y: rect.maxY - 29))
        seam.addLine(to: CGPoint(x: rect.maxX - 6, y: rect.maxY - 29))
      }
      context.fill(shape, with: .color(nature.stock))
      context.fill(
        shape,
        with: .linearGradient(
          Gradient(colors: [
            .white.opacity(selected ? 0.13 : 0.53), .white.opacity(selected ? 0 : 0.16),
          ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
      if !seam.isEmpty {
        context.stroke(
          seam, with: .color(ink.opacity(0.4)), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2.5]))
      }
      context.stroke(
        shape,
        with: .color(
          selected ? PasteTheme.ticket.accent : ink.opacity(contrast == .increased ? 0.7 : 0.22)),
        lineWidth: selected ? 1.7 : 0.7)
    }
    .shadow(color: ink.opacity(0.12), radius: 0.65, y: 1)
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}
