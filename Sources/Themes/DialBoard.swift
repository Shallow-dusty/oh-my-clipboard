import AppKit
import SwiftUI

/// Each spoke is both a selection target and a direct paste button.
private struct Spoke: Shape {
  let number: Int
  func path(in rect: CGRect) -> Path {
    let c = CGPoint(x: rect.midX, y: rect.midY)
    let r = min(rect.width, rect.height) / 2
    let middle = Double(number) * 40 - 90
    let a = Angle.degrees(middle - 19.3)
    let b = Angle.degrees(middle + 19.3)
    var p = Path()
    p.addArc(center: c, radius: r - 2, startAngle: a, endAngle: b, clockwise: false)
    p.addArc(center: c, radius: r * 0.511, startAngle: b, endAngle: a, clockwise: true)
    p.closeSubpath()
    return p
  }
}

enum BoardLayout: String, CaseIterable, Identifiable {
  case grid, wheel
  var id: String { rawValue }
  @MainActor var label: String { tr(self == .grid ? .grid : .wheel) }
  var symbol: String { self == .grid ? "square.grid.3x3" : "dial.medium" }
  static func restored(_ raw: String?, legacyTheme: String?) -> BoardLayout {
    raw.flatMap(Self.init(rawValue:)) ?? (legacyTheme == "转盘" ? .wheel : .grid)
  }
}

struct BoardLayoutControl: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    HStack(spacing: 2) {
      ForEach(BoardLayout.allCases) { layout in
        let on = layout == shelf.boardLayout
        Button {
          shelf.boardLayout = layout
        } label: {
          Image(systemName: layout.symbol).font(.system(size: 13, weight: .medium)).frame(
            width: 30, height: 25)
        }.buttonStyle(GlassTool(selected: on))
          .help(layout.label).accessibilityLabel(layout.label)
          .accessibilityAddTraits(on ? .isSelected : [])
      }
    }.accessibilityElement(children: .contain).accessibilityLabel(tr(.favoritesLayout))
  }
}

// Only the content area changes. The same nine entries drive the grid,
// clockwise sectors, keyboard shortcuts and pagination.
struct DialBoardView<Actions: View>: View {
  @ObservedObject var shelf: Shelf
  @ViewBuilder var actions: (Clip) -> Actions
  @Environment(\.clipboardTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduced
  private func take(_ c: Clip) {
    shelf.selected = c.id
    shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
  }
  private func paint(_ c: Clip?, selected: Bool) -> Color {
    if selected { return theme.accent }
    guard let c else { return Color.primary.opacity(0.045) }
    switch theme {
    case .glass: return .white.opacity(scheme == .dark ? 0.095 : 0.60)
    case .ticket: return c.nature.stock
    case .darkroom: return Color(rgb: 0x303136)
    }
  }
  private func legend(_ c: Clip, index: Int, side: CGFloat, active: Bool) -> some View {
    VStack(spacing: 3) {
      Text("⌘\(index+1)").monospacedDigit().font(.system(size: 11, weight: .semibold))
      if c.image {
        ClipPicture(clip: c, pixels: 96) { image in
          Image(nsImage: image).resizable().scaledToFill().frame(width: 32, height: 21)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }.frame(width: 32, height: 21)
      } else if let color = c.colorSample {
        RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: color))
          .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.white.opacity(0.52)))
          .frame(width: 25, height: 18)
      } else {
        Image(systemName: c.nature.glyph).font(.system(size: 15, weight: .medium)).frame(height: 18)
      }
      Text(c.title).font(.system(size: 10, weight: .medium)).lineLimit(1).truncationMode(.tail)
    }.frame(width: side * 0.174)
      .foregroundStyle(active ? theme.accentInk : Color.primary)
  }
  private func sector(_ c: Clip?, index: Int, side: CGFloat, active: Bool) -> some View {
    let shape = Spoke(number: index)
    let angle = Double(40 * index - 90) * .pi / 180
    let center = side / 2
    let position = CGPoint(
      x: center + cos(angle) * center * 0.756, y: center + sin(angle) * center * 0.756)
    return ZStack {
      shape.fill(paint(c, selected: active))
        .overlay(shape.stroke(.primary.opacity(0.13), lineWidth: 0.7))
        .allowsHitTesting(false)
      if let c {
        Button {
          take(c)
        } label: {
          ZStack {
            shape.fill(Color.clear)
            legend(c, index: index, side: side, active: active).position(position)
          }.frame(width: side, height: side).contentShape(shape)
        }.buttonStyle(SoftPress())
          .contextMenu { actions(c) }
          .accessibilityLabel("⌘\(index+1) " + c.title)
          .accessibilityAddTraits(active ? .isSelected : [])
      } else {
        Text("⌘\(index+1)").font(.caption).foregroundStyle(.tertiary).position(position)
          .allowsHitTesting(false)
      }
    }
  }
  private func hub(_ c: Clip, side: CGFloat) -> some View {
    VStack(spacing: 3) {
      Button {
        take(c)
      } label: {
        VStack(spacing: 6) {
          Mark(c: c)
          Text(c.alias ?? c.displayOrigin).font(.system(size: 12, weight: .medium)).lineLimit(1)
            .frame(maxWidth: side * 0.36)
        }.contentShape(Rectangle())
      }.buttonStyle(SoftPress()).accessibilityLabel(tr(.useCurrent))
      ItemActions(shelf: shelf, clip: c, compact: true) { actions(c) }
    }
    .frame(width: side * 0.47, height: side * 0.47)
    .background(Circle().fill(.primary.opacity(0.035)))
    .overlay(
      Circle().strokeBorder(theme.accent.opacity(0.46), lineWidth: 1).allowsHitTesting(false)
    )
    .contextMenu { actions(c) }
    .revealActionsOnHover()
  }
  private func wheel(_ entries: [Clip?], selected: Int, side: CGFloat) -> some View {
    let center = side / 2
    return ZStack {
      ForEach(0..<9, id: \.self) { index in
        sector(entries[index], index: index, side: side, active: index == selected)
      }
      if let current = entries[selected] {
        hub(current, side: side)
      }
    }.frame(width: side, height: side)
      .animation(reduced ? nil : .easeOut(duration: 0.11), value: selected)
      .onContinuousHover { phase in
        guard !shelf.editing, case .active(let point) = phase else { return }
        let x = point.x - center
        let y = point.y - center
        let r = hypot(x, y)
        guard r > center * 0.511, r < center - 2 else { return }
        let index = Int(floor((atan2(y, x) * 180 / .pi + 470) / 40)) % 9
        if let c = entries[index], c.id != shelf.selected { shelf.selected = c.id }
      }
  }
  private func card(_ c: Clip, index: Int) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("⌘\(index+1)").font(.system(size: 14, weight: .semibold, design: .rounded))
          .foregroundStyle(theme == .glass && scheme == .dark ? Color.primary : theme.accent)
        if c.dialSlot == index + 1 {
          Image(systemName: "lock.fill").font(.caption).help(tr(.assigned))
        }
        Spacer(minLength: 4)
        if !c.folders.isEmpty {
          Label(c.folders.joined(separator: " · "), systemImage: "folder").font(.caption)
            .lineLimit(1).foregroundStyle(.secondary)
        }
      }.frame(height: 25)
      Button {
        take(c)
      } label: {
        VStack(alignment: .leading, spacing: 9) {
          ContentPreview(c: c).frame(maxWidth: .infinity, maxHeight: .infinity)
          if let alias = c.alias { Text(alias).lineLimit(1).font(.headline) }
          Text(c.hint).foregroundStyle(.secondary).font(.caption).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(SoftPress()).accessibilityLabel(tr(.useItem, c.title))
    }.padding(13)
      .background { RecordTile(clip: c, selected: true, radius: 16) }
      .contextMenu { actions(c) }
  }
  var body: some View {
    let slots = shelf.dial
    let start = shelf.page(in: slots) * 9
    let entries = (0..<9).map { slots.indices.contains(start + $0) ? slots[start + $0] : nil }
    let selected =
      entries.firstIndex { $0?.id == shelf.selected && $0 != nil } ?? entries.firstIndex {
        $0 != nil
      } ?? 0
    GeometryReader { geo in
      let side = min(geo.size.height, geo.size.width * 0.60)
      HStack(spacing: 14) {
        wheel(entries, selected: selected, side: side)
        if let c = entries[selected] { card(c, index: selected).frame(height: side - 10) }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .padding(.horizontal, 14).padding(.vertical, 6)
    .disabled(shelf.editing)
  }
}
