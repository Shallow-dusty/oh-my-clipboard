import SwiftUI

enum PasteTheme: String, CaseIterable, Identifiable {
  case glass = "玻璃"
  case classic = "初版"
  case ticket = "纸签"
  case dial = "转盘"
  var id: String { rawValue }
  func size(_ style: ClipStyle) -> NSSize {
    let sizes: [(CGFloat, CGFloat)]
    switch self {
    case .glass: return style.size
    case .classic: sizes = [(395, 448), (810, 318), (722, 488)]
    case .ticket: sizes = [(474, 554), (846, 412), (742, 545)]
    case .dial: sizes = [(590, 407), (810, 351), (680, 562)]
    }
    let (w, h) = sizes[style.rawValue]
    return NSSize(width: w, height: h)
  }
}
struct ThemeMenu: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    if !shelf.sample {
      Button("设置…") { shelf.onSettings?() }
      Toggle("在菜单栏显示", isOn: $shelf.showsMenuBar)
      Toggle("显示截图浮窗", isOn: $shelf.showScreenshotThumbnail)
      Divider()
    }
    if shelf.positionSaved {
      Button("恢复跟随鼠标") { shelf.onResetPosition?() }
    }
    Menu("主题") {
      ForEach(PasteTheme.allCases) { t in
        Button {
          shelf.chooseTheme(t)
        } label: {
          if shelf.theme == t {
            Label(t.rawValue, systemImage: "checkmark")
          } else {
            Text(t.rawValue)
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
    Group {
      switch shelf.welcome ? PasteTheme.glass : shelf.theme {
      case .glass: PanelView(shelf: shelf)
      case .ticket: TicketPanelView(shelf: shelf)
      case .classic: ClassicPanelView(shelf: shelf).clipShape(RoundedRectangle(cornerRadius: 16))
      case .dial: DialPanelView(shelf: shelf).clipShape(RoundedRectangle(cornerRadius: 15))
      }
    }
    .allowsHitTesting(!shelf.confirming)
    .accessibilityHidden(shelf.confirming)
    .overlay(alignment: .top) {
      if !shelf.welcome {
        PanelGrip(
          lightInk: (shelf.theme == .glass && shelf.clearGlass)
            || (shelf.theme == .dial && shelf.style != .list)
        ) { frame in shelf.onMovePanel?(frame) }
        .frame(width: 100, height: 15)
      }
    }
    .overlay {
      if let request = shelf.pendingClear {
        RemovalConfirmation(
          shelf: shelf, title: request.title, detail: request.detail, action: request.kind.rawValue
        )
        .transition(
          reduced
            ? .opacity
            : .scale(scale: 0.965, anchor: .init(x: 0.76, y: 0.29)).combined(with: .opacity))
      } else if shelf.prompt != nil {
        RemovalConfirmation(
          shelf: shelf, title: "删除这条记录？", detail: "历史、置顶和收藏中的这条记录都会删除。", action: "删除")
      } else if shelf.confirmUnstar != nil {
        RemovalConfirmation(
          shelf: shelf, title: "取消这条收藏？", detail: "分组、别名和收藏快捷位也会移除。内容仍在历史中，置顶状态不变。", action: "取消收藏"
        )
      }
    }.animation(
      reduced || !shelf.confirming || shelf.theme != .glass
        ? nil : .spring(response: 0.24, dampingFraction: 0.87),
      value: shelf.confirming)
  }
}
