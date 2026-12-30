import SwiftUI

// The hit area never moves. Only the material and its symbol follow the pointer.
enum GlassMotion {
  static let settle = Animation.spring(response: 0.32, dampingFraction: 0.72)
  static let touch = Animation.easeOut(duration: 0.085)
  static let track = Animation.interactiveSpring(response: 0.13, dampingFraction: 0.86)
  static func pull(_ distance: CGFloat, limit: CGFloat) -> CGFloat {
    limit * tanh(distance / (limit * 3.2))
  }
  static func segment(_ p: CGPoint) -> ClipStyle? {
    guard (0...126).contains(p.x), (0...34).contains(p.y) else { return nil }
    return ClipStyle(rawValue: min(2, max(0, Int((p.x - 3) / 40))))
  }
}

// A narrow highlight on the illuminated edge, softer reflected light below it.
// No blur, distortion, or compositing filter touches the clipboard contents.
struct LensPane: View {
  var radius: CGFloat = 30
  var tint: Color = .clear
  var strength: Double = 1
  var point: UnitPoint = .init(x: 0.34, y: 0.1)
  var pressed = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.colorSchemeContrast) private var contrast
  var body: some View {
    let edge = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let dark = scheme == .dark
    let light: Double = dark ? 0.38 : 0.9
    ZStack {
      if solid || contrast == .increased {
        edge.fill(Color(nsColor: .controlBackgroundColor))
        edge.fill(tint)
        edge.strokeBorder(.primary.opacity(0.54), lineWidth: 1)
      } else {
        edge.fill(
          dark
            ? Color.white.opacity(pressed ? 0.19 : 0.115)
            : Color.white.opacity(pressed ? 0.46 : 0.71))
        edge.fill(tint)
        edge.fill(
          LinearGradient(
            colors: [
              .white.opacity(dark ? 0.095 : 0.33), .clear, .black.opacity(pressed ? 0.085 : 0.028),
            ], startPoint: .top, endPoint: .bottom))
        edge.fill(
          RadialGradient(
            colors: [.white.opacity(pressed ? 0.24 : 0.105), .clear], center: point, startRadius: 0,
            endRadius: 27))
        edge.strokeBorder(
          LinearGradient(
            stops: [
              .init(color: .white.opacity(light), location: 0),
              .init(color: .white.opacity(light * 0.33), location: 0.28),
              .init(color: .black.opacity(dark ? 0.15 : 0.085), location: 0.58),
              .init(color: .white.opacity(light * 0.74), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.9)
        edge.inset(by: 1.2).strokeBorder(
          LinearGradient(
            colors: [.white.opacity(0.12), .clear, .white.opacity(0.09)], startPoint: .top,
            endPoint: .bottom), lineWidth: 1.2)
      }
    }.shadow(
      color: .black.opacity(dark ? 0.17 : 0.11), radius: pressed ? 1 : 3, y: pressed ? 0.5 : 1.2
    )
    .opacity(strength).allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct GlassTool: PrimitiveButtonStyle {
  var selected = false
  var tint: Color = .accentColor
  var raised = false
  var stretch = true
  func makeBody(configuration: Configuration) -> some View {
    Face(control: configuration, selected: selected, tint: tint, raised: raised, stretch: stretch)
  }
  private struct Face: View {
    let control: PrimitiveButtonStyleConfiguration
    let selected: Bool
    let tint: Color
    let raised: Bool
    let stretch: Bool
    @Environment(\.clipboardTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @State private var over = false
    @GestureState private var contact: DragGesture.Value?
    var body: some View {
      let active = enabled && contact != nil
      let travel = contact?.translation ?? .zero
      let dx = reduced || !stretch ? 0 : GlassMotion.pull(travel.width, limit: 6)
      let dy = reduced || !stretch ? 0 : GlassMotion.pull(travel.height, limit: 4)
      let pressed = active && !reduced
      let hot = over && enabled
      let factor: CGFloat = pressed ? 0.93 : (hot && !reduced ? 1.038 : 1)
      let base = selected ? tint.opacity(raised ? 0.94 : (scheme == .dark ? 0.5 : 0.175)) : .clear
      let ink =
        selected
        ? (raised || scheme == .dark ? Color.white : tint)
        : Color.primary.opacity(hot || active ? 1 : 0.80)
      let highlight = raised ? theme.accentInk : theme.accent
      let labelColor =
        theme == .glass
        ? ink : selected ? highlight : Color.primary.opacity(hot || active ? 1 : 0.85)
      Button(control).buttonStyle(.plain).foregroundStyle(labelColor)
        .background {
          Group {
            if theme != .glass {
              MaterialControl(
                theme: theme, selected: selected, prominent: raised, pressed: active,
                strength: active || hot || selected ? 1 : 0)
            } else {
              LensPane(
                tint: base, strength: active || hot || selected ? 1 : (raised ? 0.68 : 0),
                point: UnitPoint(x: 0.45 + dx / 15, y: 0.25 + dy / 15), pressed: active
              )
            }
          }
          .scaleEffect(x: factor + abs(dx) * 0.026, y: factor + abs(dy) * 0.032)
          .offset(x: dx, y: dy)
        }
        .scaleEffect(pressed ? 0.96 : 1)
        .offset(x: dx * 0.27, y: dy * 0.27)
        .opacity(enabled ? 1 : 0.47)
        .animation(reduced ? nil : (active ? GlassMotion.track : GlassMotion.settle), value: travel)
        .animation(reduced ? nil : (active ? GlassMotion.touch : GlassMotion.settle), value: active)
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: over)
        .animation(reduced ? nil : GlassMotion.settle, value: selected)
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .overlay { interaction }
    }
    @ViewBuilder var interaction: some View {
      if stretch && enabled {
        GeometryReader { geo in
          Color.clear.contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($contact) { v, state, _ in state = v }
                .onEnded { v in
                  guard CGRect(origin: .zero, size: geo.size).contains(v.location) else { return }
                  control.trigger()
                })
        }.accessibilityHidden(true)
      }
    }
  }
}

struct GlassTrack: View {
  @Environment(\.clipboardTheme) private var theme

  @Environment(\.colorScheme) private var scheme
  var body: some View {
    if theme == .glass {
      Capsule().fill(.black.opacity(scheme == .dark ? 0.16 : 0.06))
        .overlay(
          Capsule().strokeBorder(
            LinearGradient(
              colors: [.black.opacity(0.105), .clear, .white.opacity(0.23)], startPoint: .top,
              endPoint: .bottom), lineWidth: 0.85)
        )
        .allowsHitTesting(false)
    } else {
      let shape = RoundedRectangle(cornerRadius: theme.controlRadius + 3, style: .continuous)
      shape.fill(theme == .ticket ? Color(rgb: 0xEAE0CE) : Color(rgb: 0x111214))
        .overlay(
          shape.strokeBorder(.primary.opacity(theme == .ticket ? 0.12 : 0.16), lineWidth: 0.8)
        )
        .allowsHitTesting(false)
    }
  }
}

struct GlassSwitcher: View {
  @Environment(\.clipboardTheme) private var theme

  @ObservedObject var shelf: Shelf
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.colorScheme) private var scheme
  @GestureState private var contact: CGPoint?
  @State private var hovering: ClipStyle?
  private func choose(_ style: ClipStyle) {
    guard shelf.style != style else { return }
    shelf.cancelEdits()
    shelf.switchTo(style)
  }
  var body: some View {
    let current = CGFloat(shelf.style.rawValue) * 40 + 23
    let indicated = contact.flatMap(GlassMotion.segment) ?? shelf.style
    let x = contact?.x ?? current
    let y = contact?.y ?? 17
    let pressed = contact != nil && !reduced
    let bound = min(103, max(23, x))
    let center = pressed ? bound + GlassMotion.pull(x - bound, limit: 5) : current
    let reach = pressed ? min(8, abs(center - current) * 0.17) : 0
    ZStack {
      GlassTrack()
      if let hovering, hovering != shelf.style && contact == nil {
        Capsule().fill(.primary.opacity(0.055)).frame(width: 39, height: 27)
          .offset(x: CGFloat(hovering.rawValue - 1) * 40).allowsHitTesting(false)
      }
      Group {
        if theme == .glass {
          LensPane(point: .init(x: 0.28 + (center - 23) / 205, y: 0.08), pressed: pressed)
        } else {
          MaterialControl(
            theme: theme, selected: true, prominent: true, pressed: pressed, strength: 1)
        }
      }
      .frame(width: pressed ? 44 + reach : 40, height: pressed ? 32 : 28)
      .offset(x: center - 63, y: pressed ? GlassMotion.pull(y - 17, limit: 3) : 0)
      .animation(
        reduced ? nil : (pressed ? GlassMotion.track : GlassMotion.settle), value: center
      )
      .animation(
        reduced ? nil : (pressed ? GlassMotion.touch : GlassMotion.settle), value: pressed)
      HStack(spacing: 0) {
        ForEach(ClipStyle.allCases) { style in
          let active = style == indicated
          Image(systemName: style.symbol)
            .symbolVariant(active && style == .board ? .fill : .none)
            .font(.system(size: 14, weight: active ? .semibold : .medium))
            .foregroundStyle(
              active && theme != .glass
                ? theme.accentInk : Color.primary.opacity(active || hovering == style ? 1 : 0.65)
            )
            .scaleEffect(active && pressed ? 1.09 : 1)
            .animation(reduced ? nil : GlassMotion.settle, value: active)
            .frame(width: 40, height: 32).contentShape(Rectangle()).help(style.label)
        }
      }
    }.frame(width: 126, height: 34)
      .contentShape(Capsule())
      .onContinuousHover { phase in
        if case .active(let p) = phase { hovering = GlassMotion.segment(p) } else { hovering = nil }
      }
      .gesture(
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
          .updating($contact) { v, state, _ in state = v.location }
          .onEnded { v in if let style = GlassMotion.segment(v.location) { choose(style) } }
      )
      .accessibilityRepresentation {
        HStack {
          ForEach(ClipStyle.allCases) { style in
            Button(style.label) { choose(style) }.accessibilityAddTraits(
              style == shelf.style ? .isSelected : [])
          }
        }
      }
  }
}

struct RecordTile: View {
  let clip: Clip
  let selected: Bool
  let radius: CGFloat
  var row = false
  var film = false
  @Environment(\.clipboardTheme) private var theme
  var body: some View {
    switch theme {
    case .glass: GlassTile(selected: selected, radius: radius, row: row)
    case .ticket: TicketTile(nature: clip.nature, selected: selected, row: row, film: film)
    case .darkroom: DarkroomTile(selected: selected, row: row)
    }
  }
}

private struct GlassTile: View {
  var selected: Bool
  var radius: CGFloat
  var row = false
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduced
  @Environment(\.colorSchemeContrast) var contrast
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let dark = scheme == .dark
    ZStack {
      if !row {
        shape.fill(.background.opacity(dark ? 0.24 : 0.49))
        shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.65)
      }
      if selected {
        shape.fill(Color.accentColor.opacity(row ? (dark ? 0.31 : 0.13) : (dark ? 0.16 : 0.07)))
        shape.fill(
          LinearGradient(
            colors: [.white.opacity(dark ? 0.09 : 0.25), .clear], startPoint: .topLeading,
            endPoint: .bottomTrailing))
        shape.strokeBorder(
          LinearGradient(
            colors: [
              .white.opacity(dark ? 0.36 : 0.76), .accentColor.opacity(0.33), .white.opacity(0.18),
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        if !row || contrast == .increased {
          shape.strokeBorder(Color.accentColor.opacity(0.84), lineWidth: 1.5)
        }
      }
    }.animation(reduced ? nil : .easeOut(duration: 0.12), value: selected)
      .allowsHitTesting(false)
  }
}

// Only the thin rim receives light. A window-local tracking area keeps pointer updates
// off the SwiftUI list, so scrolling images never invalidates the whole panel.
struct EdgeGlint: NSViewRepresentable {
  func makeNSView(context: Context) -> RimView { RimView(frame: .zero) }
  func updateNSView(_ view: RimView, context: Context) {}
}
final class RimView: NSView {
  private let shine = CAGradientLayer()
  private let ring = CAShapeLayer()
  private var area: NSTrackingArea?
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    setAccessibilityElement(false)
    ring.fillColor = nil
    ring.strokeColor = NSColor.white.cgColor
    ring.lineWidth = 1.5
    layer?.mask = ring
    shine.type = .radial
    shine.startPoint = CGPoint(x: 0.5, y: 0.5)
    shine.endPoint = CGPoint(x: 1, y: 1)
    shine.colors = [
      NSColor.white.withAlphaComponent(0.75).cgColor, NSColor.white.withAlphaComponent(0).cgColor,
    ]
    shine.bounds = CGRect(x: 0, y: 0, width: 228, height: 228)
    shine.opacity = 0
    layer?.addSublayer(shine)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func layout() {
    super.layout()
    ring.frame = bounds
    ring.path = CGPath(
      roundedRect: bounds.insetBy(dx: 1.2, dy: 1.2), cornerWidth: 24, cornerHeight: 24,
      transform: nil)
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    let zone = NSTrackingArea(
      rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseMoved, .mouseEnteredAndExited],
      owner: self, userInfo: nil)
    addTrackingArea(zone)
    area = zone
  }
  override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
  override func mouseExited(with event: NSEvent) { shine.opacity = 0 }
  override func mouseMoved(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    let distance = min(p.x, p.y, bounds.width - p.x, bounds.height - p.y)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    shine.position = p
    shine.opacity = Float(max(0, min(1, 1 - distance / 90)))
    CATransaction.commit()
  }
}

struct MenuGleam: ViewModifier {
  @Environment(\.clipboardTheme) private var theme

  @State private var hovered = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  func body(content: Content) -> some View {
    content.background {
      if theme == .glass {
        LensPane(strength: hovered ? 1 : 0).padding(.horizontal, -2)
      } else {
        MaterialControl(
          theme: theme, selected: false, prominent: false, pressed: false, strength: hovered ? 1 : 0
        )
      }
    }
    .onHover { hovered = $0 }.animation(reduced ? nil : .easeOut(duration: 0.13), value: hovered)
  }
}
