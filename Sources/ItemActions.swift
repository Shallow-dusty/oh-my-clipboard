import SwiftUI

extension Clip {
  @MainActor var nameAction: String {
    tr(starred ? (alias == nil ? .nameFavorite : .renameFavorite) : .favoriteAndName)
  }
  @MainActor var favoriteAction: String {
    tr(starred ? .removeFavorite : .addFavorite) + (starred && hasFavoriteDetails ? "…" : "")
  }
  var hasFavoriteDetails: Bool { alias != nil || !folders.isEmpty || dialSlot != nil }
}

extension Shelf {
  func slotLabel(_ n: Int) -> String {
    items.contains(where: { $0.dialSlot == n }) ? tr(.slotTaken, n) : "⌘\(n)"
  }
  func requestFavorite(_ id: UUID) {
    guard let c = items.first(where: { $0.id == id }) else { return }
    preview = nil
    if c.starred && c.hasFavoriteDetails {
      confirmUnstar = id
    } else {
      star(id)
    }
  }
  var confirming: Bool {
    pendingGroupDeletion != nil || pendingClear != nil || confirmUnstar != nil || prompt != nil
  }
}

extension EnvironmentValues {
  @Entry var itemActionsVisible = false
}

private struct ActionHover: ViewModifier {
  @State private var inside = false
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
  func body(content: Content) -> some View {
    content
      .transformEnvironment(\.itemActionsVisible) { visible in
        visible = visible || inside || voiceOver || switchControl
      }
      .contentShape(.interaction, Rectangle())
      .onHover { inside = $0 }
      .onDisappear { inside = false }
  }
}
extension View {
  // One continuous region covers both the paste target and its adjacent controls.
  func revealActionsOnHover() -> some View { modifier(ActionHover()) }
}

// The controls are siblings/overlays of the pick button. Nothing here invokes onPaste.
struct ItemActions<Items: View>: View {
  @ObservedObject var shelf: Shelf
  let clip: Clip
  var compact = false
  var shortcut: Int? = nil
  @Environment(\.clipboardTheme) private var theme
  @Environment(\.itemActionsVisible) private var revealed
  @Environment(\.accessibilityReduceMotion) private var reduced
  @ViewBuilder var menu: () -> Items

  private var side: CGFloat { compact ? 22 : 27 }
  @ViewBuilder private func flag(_ favorite: Bool) -> some View {
    let on = favorite ? clip.starred : clip.pinned
    let label =
      favorite ? (on ? tr(.removeFavorite) : tr(.addFavorite)) : (on ? tr(.unpin) : tr(.pin))
    let glyph = favorite ? "bookmark" : "pin"
    Button {
      shelf.preview = nil
      if favorite { shelf.requestFavorite(clip.id) } else { shelf.pin(clip.id) }
    } label: {
      Image(systemName: glyph + (on ? ".fill" : ""))
        .font(.system(size: compact ? 11.5 : 13, weight: .medium))
        .rotationEffect(.degrees(favorite ? 0 : 30))
        .foregroundStyle(
          on ? (favorite ? theme.bookmark : theme.pin) : Color.primary.opacity(0.60)
        )
        .frame(width: side, height: side)
        .contentShape(Rectangle())
    }.buttonStyle(RowToolStyle())
      .help(label).accessibilityLabel(label + " · " + clip.title)
      .accessibilityIdentifier(glyph + "." + clip.id.uuidString)
      .accessibilityAddTraits(on ? .isSelected : [])
      .opacity(on || revealed ? 1 : 0)
      .allowsHitTesting(on || revealed)
      .accessibilityHidden(!on && !revealed)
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
        .help(tr(.moreActions)).accessibilityLabel(tr(.moreActions) + " · " + clip.title)
        .accessibilityIdentifier("actions." + clip.id.uuidString)
        .opacity(revealed ? 1 : 0)
        .allowsHitTesting(revealed)
        .accessibilityHidden(!revealed)
        .overlay {
          if !revealed, let shortcut {
            Text("⌘\(shortcut)").font(
              .system(size: 11, weight: .medium, design: theme.secondaryDesign)
            ).monospacedDigit()
              .foregroundStyle(theme == .darkroom ? theme.accent : Color.secondary)
              .allowsHitTesting(false)
          }
        }
    }
    .fixedSize().disabled(shelf.editing)
    .animation(reduced ? nil : .easeOut(duration: 0.12), value: revealed)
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
