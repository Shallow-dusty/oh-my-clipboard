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

struct DialBoardView<Actions: View>: View {
  @ObservedObject var shelf: Shelf
  var entries: [Clip]
  @ViewBuilder var actions: (Clip) -> Actions
  @Environment(\.accessibilityReduceMotion) private var reduced
  private let colors: [Color] = [
    Color(red: 1, green: 0.76, blue: 0.16), Color(red: 0.65, green: 0.90, blue: 1),
    Color(red: 1, green: 0.66, blue: 0.64), Color(red: 0.73, green: 0.9, blue: 0.5),
    Color(red: 0.87, green: 0.77, blue: 1), Color(red: 1, green: 0.77, blue: 0.59),
    Color(red: 0.53, green: 0.85, blue: 0.79), Color(red: 0.80, green: 0.83, blue: 1),
    Color(red: 1, green: 0.68, blue: 0.85),
  ]
  private var list: [Clip?] { shelf.dial }
  private var current: Int { shelf.page(in: list) }
  private var count: Int { (list.count + 8) / 9 }
  private func group(_ name: String) -> some View {
    let active = shelf.scope == name
    let symbol =
      ["最近": "clock", "图片": "photo", "固定": "pin", "链接": "link", "收藏": "star"][name] ?? "folder"
    return Button {
      shelf.filter(name)
    } label: {
      HStack(spacing: 10) {
        Image(systemName: symbol).frame(width: 16).foregroundStyle(
          active ? TakeTheme.yuzu : Color.white.opacity(0.58))
        Text(name).font(.system(size: 13, weight: active ? .semibold : .regular)).lineLimit(1)
        Spacer(minLength: 0)
        if active { Circle().fill(TakeTheme.yuzu).frame(width: 5, height: 5) }
      }.padding(.horizontal, 11).frame(height: 33).contentShape(Rectangle())
        .background(
          active ? Color.white.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 8)
        )
        .foregroundStyle(active ? .white : Color.white.opacity(0.8))
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }
  private var groupSelector: some View {
    VStack(alignment: .leading, spacing: 8) {
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(shelf.base, id: \.self) { group($0) }
          if !shelf.groups.isEmpty {
            Text("我的分组").font(.caption).foregroundStyle(.secondary).padding(.leading, 12).padding(
              .top, 14)
            ForEach(shelf.groups, id: \.self) { group($0) }
          }
        }
      }
      HStack(spacing: 8) {
        Button {
          shelf.turnPage(-1)
        } label: {
          Image(systemName: "chevron.left").frame(width: 22, height: 25)
        }.disabled(current == 0).help("上一页").accessibilityLabel("上一页")
        Text("\(current+1) / \(count)").font(.system(size: 12, design: .monospaced))
        Button {
          shelf.turnPage(1)
        } label: {
          Image(systemName: "chevron.right").frame(width: 22, height: 25)
        }.disabled(current + 1 == count).help("下一页").accessibilityLabel("下一页")
      }.buttonStyle(.plain).frame(maxWidth: .infinity)
    }.padding(13).frame(width: 157).background(TakeTheme.ash)
  }
  @ViewBuilder private func legend(_ item: Clip?, _ index: Int, _ width: CGFloat, _ bright: Bool)
    -> some View
  {
    VStack(spacing: 3) {
      HStack(spacing: 3) {
        if item?.dialSlot == index + 1 { Image(systemName: "lock.fill").font(.system(size: 9)) }
        Text("⌘\(index+1)").font(.system(size: 11, weight: .semibold, design: .rounded))
      }
      if let c = item {
        if c.image {
          PreviewSurface(c: c).frame(width: width * 0.65, height: 24)
        } else {
          Image(systemName: TakeTheme.symbol(c)).font(.system(size: 17, weight: .medium)).frame(
            height: 22)
        }
        Text(c.alias ?? c.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
          .truncationMode(.middle)
      }
    }.frame(width: width).foregroundStyle(
      bright ? TakeTheme.coal : item == nil ? .white.opacity(0.36) : colors[index])
  }
  @ViewBuilder private func ring(_ entries: [Clip?], _ side: CGFloat) -> some View {
    let radius = side / 2
    let half = sizeForCenter(side)
    let selected =
      shelf.selected.flatMap { id in entries.firstIndex(where: { $0?.id == id }) }
      ?? entries.firstIndex(where: { $0 != nil })
    ZStack {
      ForEach(0..<9, id: \.self) { i in
        let item: Clip? = i < entries.count ? entries[i] : nil
        let angle = (Double(i) * 40 - 90) * Double.pi / 180
        let active = i == selected
        let spoke = Spoke(number: i)
        let bg =
          active ? colors[i] : item == nil ? Color.white.opacity(0.04) : colors[i].opacity(0.13)
        spoke.fill(bg)
        let x = radius + cos(angle) * radius * 0.753
        let y = radius + sin(angle) * radius * 0.753
        if let c = item {
          Button {
            shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
          } label: {
            ZStack {
              spoke.fill(Color.clear)
              legend(c, i, side * 0.174, active).position(x: x, y: y)
            }.frame(width: side, height: side).contentShape(spoke)
          }.buttonStyle(.plain).accessibilityLabel("⌘\(i+1) " + c.title)
            .contextMenu { actions(c) }
        } else {
          legend(nil, i, side * 0.17, false).position(x: x, y: y).allowsHitTesting(false)
        }
      }
      if let i = selected, let c = entries[i] {
        Button {
          shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
        } label: {
          ZStack {
            Circle().fill(TakeTheme.ash)
              .overlay(Circle().strokeBorder(colors[i].opacity(0.74), lineWidth: 1))
            VStack(spacing: 7) {
              HStack(spacing: 5) {
                if c.pinned { Image(systemName: "pin.fill") }
                Text(c.alias ?? c.origin).lineLimit(1)
              }.font(.system(size: 12, weight: .medium)).foregroundStyle(colors[i])
              PreviewSurface(c: c, wheel: true).frame(width: half * 0.79, height: half * 0.43)
              HStack(spacing: 7) {
                Text(TakeTheme.kind(c))
                if c.starred { Image(systemName: "star.fill") }
                Image(systemName: "return")
              }.font(.system(size: 11)).foregroundStyle(.secondary)
            }.frame(width: half * 0.8)
          }.frame(width: half, height: half).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel("取用当前项").contextMenu { actions(c) }
      } else {
        VStack(spacing: 9) {
          Image(systemName: "circle.dashed").font(.title)
          Text(shelf.query.isEmpty ? "分组暂无内容" : "没有匹配项")
          Button("查看最近") {
            shelf.query = ""
            shelf.filter("最近")
          }.buttonStyle(.plain).foregroundStyle(TakeTheme.yuzu)
        }
      }
    }
    .frame(width: side, height: side)
    .animation(reduced ? nil : .easeOut(duration: 0.13), value: shelf.selected)
    .onContinuousHover { phase in
      guard shelf.naming == nil, shelf.addTo == nil, case .active(let point) = phase else { return }
      let dx = point.x - radius
      let dy = point.y - radius
      let r = hypot(dx, dy)
      if r < radius * 0.5 || r > radius { return }
      let i = Int(floor((atan2(dy, dx) * 180 / Double.pi + 90 + 20 + 360) / 40)) % 9
      if i < entries.count, let c = entries[i], shelf.selected != c.id { shelf.selected = c.id }
    }
  }
  private func sizeForCenter(_ size: CGFloat) -> CGFloat { size * 0.49 }
  var body: some View {
    let slots = list
    let offset = shelf.page(in: slots) * 9
    let visible = Array(slots.dropFirst(offset).prefix(9))
    HStack(spacing: 0) {
      groupSelector
      GeometryReader { g in
        let size = max(1, min(g.size.width, g.size.height) - 18)
        ring(visible, size)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.background(TakeTheme.coal).foregroundStyle(.white).frame(
      maxWidth: .infinity, maxHeight: .infinity)
  }
}
