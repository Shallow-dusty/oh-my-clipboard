import SwiftUI

extension Clip {
  var hasFavoriteDetails: Bool { alias != nil || !folders.isEmpty || dialSlot != nil }
}

extension Shelf {
  func requestFavorite(_ id: UUID) {
    guard let c = items.first(where: { $0.id == id }) else { return }
    preview = nil
    if c.starred && c.hasFavoriteDetails {
      confirmUnstar = id
    } else {
      star(id)
    }
  }
  var confirming: Bool { pendingClear != nil || confirmUnstar != nil }
}

// The controls are siblings/overlays of the pick button. Nothing here invokes onPaste.
struct ItemActions<Items: View>: View {
  @ObservedObject var shelf: Shelf
  let clip: Clip
  var compact = false
  @ViewBuilder var menu: () -> Items

  private var side: CGFloat { compact ? 22 : 27 }
  @ViewBuilder private func flag(_ favorite: Bool) -> some View {
    let on = favorite ? clip.starred : clip.pinned
    let label = favorite ? (on ? "取消收藏" : "收藏") : (on ? "取消固定" : "固定到顶部")
    let glyph = favorite ? "bookmark" : "pin"
    Button {
      shelf.preview = nil
      if favorite { shelf.requestFavorite(clip.id) } else { shelf.pin(clip.id) }
    } label: {
      Image(systemName: glyph + (on ? ".fill" : ""))
        .font(.system(size: compact ? 11.5 : 13, weight: .medium))
        .rotationEffect(.degrees(favorite ? 0 : 30))
        .foregroundStyle(
          on ? (favorite ? Color.accentColor : Color.orange) : Color.primary.opacity(0.60)
        )
        .frame(width: side, height: side)
        .contentShape(Rectangle())
    }.buttonStyle(RowToolStyle())
      .help(label).accessibilityLabel(label + " · " + clip.title)
      .accessibilityIdentifier(glyph + "." + clip.id.uuidString)
      .accessibilityAddTraits(on ? .isSelected : [])
  }
  var body: some View {
    HStack(spacing: 0) {
      flag(false)
      flag(true)
      Menu(content: menu) {
        Image(systemName: "ellipsis").font(.system(size: compact ? 11 : 13, weight: .semibold))
          .frame(width: side - 4, height: side).contentShape(Rectangle())
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .frame(width: side, height: side).modifier(MenuGleam())
        .help("更多操作").accessibilityLabel("更多操作 · " + clip.title)
        .accessibilityIdentifier("actions." + clip.id.uuidString)
    }.fixedSize().disabled(shelf.editing)
  }
}
private struct RowToolStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduce
  func makeBody(configuration: Configuration) -> some View {
    LabelView(label: configuration.label, pressed: configuration.isPressed, reduce: reduce)
  }
  private struct LabelView: View {
    let label: ButtonStyleConfiguration.Label
    let pressed: Bool
    let reduce: Bool
    @State private var hovered = false
    var body: some View {
      label.background { Circle().fill(.primary.opacity(pressed ? 0.15 : hovered ? 0.08 : 0)) }
        .scaleEffect(reduce ? 1 : pressed ? 0.90 : hovered ? 1.07 : 1)
        .onHover { hovered = $0 }
        .animation(reduce ? nil : .snappy(duration: 0.14), value: pressed)
        .animation(reduce ? nil : .easeOut(duration: 0.12), value: hovered)
    }
  }
}
