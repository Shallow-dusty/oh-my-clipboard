import SwiftUI

enum PasteTheme: String, CaseIterable, Identifiable {
  case glass = "玻璃"
  case ticket = "纸签"
  case darkroom = "暗房"
  var id: String { rawValue }
  @MainActor var label: String {
    switch self {
    case .glass: tr(.glass)
    case .ticket: tr(.ticket)
    case .darkroom: tr(.darkroom)
    }
  }

  static func restored(_ name: String?) -> PasteTheme {
    if name == "转盘" { return .darkroom }
    return name.flatMap(Self.init(rawValue:)) ?? .glass
  }
}
extension EnvironmentValues {
  @Entry var clipboardTheme: PasteTheme = .glass
}
struct ThemeMenu: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    if !shelf.sample {
      Button(tr(.openSettings)) { shelf.onSettings?() }
      Toggle(tr(.menuIcon), isOn: $shelf.showsMenuBar)
      Toggle(tr(.shotToggle), isOn: $shelf.showScreenshotThumbnail)
      Divider()
    }
    if shelf.positionSaved {
      Button(tr(.resetPosition)) { shelf.onResetPosition?() }
    }
    Divider()
    Menu(tr(.appearance)) {
      ForEach(PasteTheme.allCases) { t in
        Button {
          shelf.chooseTheme(t)
        } label: {
          if shelf.theme == t {
            Label(t.label, systemImage: "checkmark")
          } else {
            Label(t.label, systemImage: t.symbol)
          }
        }
      }
    }
  }
}
struct GlassStyleMenu: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    Menu(tr(.material)) {
      ForEach([false, true], id: \.self) { clear in
        Button {
          shelf.clearGlass = clear
        } label: {
          let title = tr(clear ? .clearGlass : .regularGlass)
          if shelf.clearGlass == clear {
            Label(title, systemImage: "checkmark")
          } else {
            Text(title)
          }
        }
      }
    }
  }
}
struct OhMyClipboardRoot: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @ObservedObject var shelf: Shelf
  var body: some View {
    PanelView(shelf: shelf)
      .environment(\.locale, Interface.shared.locale)
      .allowsHitTesting(!shelf.confirming)
      .accessibilityHidden(shelf.confirming)
      .overlay(alignment: .top) {
        if !shelf.welcome {
          PanelGrip(
            lightInk: (shelf.theme == .glass && shelf.clearGlass)
              || shelf.theme == .darkroom
          ) { frame in shelf.onMovePanel?(frame) }
          .frame(width: 100, height: 15)
        }
      }
      .overlay {
        if let name = shelf.pendingGroupDeletion {
          RemovalConfirmation(
            shelf: shelf, title: tr(.deleteGroupTitle, name), detail: tr(.deleteGroupDetail),
            action: tr(.deleteGroup))
        } else if let request = shelf.pendingClear {
          RemovalConfirmation(
            shelf: shelf, title: request.title, detail: request.detail,
            action: request.kind.label
          )
          .transition(
            reduced
              ? .opacity
              : .scale(scale: 0.965, anchor: .init(x: 0.76, y: 0.29)).combined(with: .opacity))
        } else if let id = shelf.prompt {
          RemovalConfirmation(
            shelf: shelf, title: tr(.deleteTitle),
            detail: tr(
              shelf.items.contains(where: { $0.id == id && $0.starred })
                ? .deleteSavedBody : .deleteBody), action: tr(.delete))
        } else if shelf.confirmUnstar != nil {
          RemovalConfirmation(
            shelf: shelf, title: tr(.removeTitle), detail: tr(.removeBody),
            action: tr(.remove)
          )
        }
      }.animation(
        reduced || !shelf.confirming
          ? nil : .spring(response: 0.24, dampingFraction: 0.87),
        value: shelf.confirming)
  }
}
