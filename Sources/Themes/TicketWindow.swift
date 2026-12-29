import AppKit
import SwiftUI

private struct BackgroundBlur: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let v = NSVisualEffectView()
    v.material = .popover
    v.blendingMode = .behindWindow
    v.state = .active
    return v
  }
  func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}
private struct TicketSurface: View {
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceTransparency) var solid
  var body: some View {
    let dark = scheme == .dark
    let face = Color(rgb: dark ? 0x262625 : 0xf8f8f6)
    ZStack {
      if !solid { BackgroundBlur() }
      face.opacity(solid ? 1 : 0.76)
      if !solid {
        LinearGradient(
          colors: [
            .white.opacity(dark ? 0.025 : 0.27), .clear, .black.opacity(dark ? 0.14 : 0.018),
          ], startPoint: .topLeading, endPoint: .bottomTrailing)
      }
    }
  }
}
private struct GlassPill: View {
  @Environment(\.accessibilityReduceTransparency) var solid
  @Environment(\.colorScheme) var scheme
  var body: some View {
    if #available(macOS 26.0, *), !solid {
      Capsule().fill(scheme == .dark ? .white.opacity(0.08) : .white.opacity(0.54)).glassEffect(
        .regular.interactive(), in: .capsule)
    } else {
      Capsule().fill(scheme == .dark ? Color(rgb: 0x545453) : .white)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.05), lineWidth: 0.7))
    }
  }
}
private enum InputFocus { case find, group, title }

struct TicketPanelView: View {
  @ObservedObject var shelf: Shelf
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
  @Environment(\.colorScheme) private var scheme
  @Namespace private var selection
  @Namespace private var paper
  @Namespace private var toolbar
  @FocusState private var focus: InputFocus?
  @State private var removal: UUID?
  @State private var hover: UUID?
  @State private var hoverJob: Task<Void, Never>?
  @State private var transient: UUID?
  private var spring: Animation? { reduce ? nil : .spring(duration: 0.34, bounce: 0.17) }
  private var dark: Bool { scheme == .dark }
  private var accent: Color { dark ? Color(rgb: 0xffac68) : Color(rgb: 0xb6400a) }
  private var muted: Color { dark ? Color(rgb: 0xbcbcb9) : Color(rgb: 0x646462) }
  private var selectedSurface: Color { dark ? Color(rgb: 0x464647) : .white }
  private var names: [String: String] {
    ["最近": "clock.arrow.circlepath", "图片": "photo.on.rectangle.angled", "固定": "pin", "收藏": "star"]
  }
  private func act(_ fn: () -> Void) { withAnimation(spring, fn) }
  private func flag(_ c: Clip, star: Bool) {
    if star && c.starred && (c.alias != nil || !c.folders.isEmpty) {
      shelf.confirmUnstar = c.id
      return
    }
    stopHover()
    act {
      if star { shelf.star(c.id) } else { shelf.pin(c.id) }
    }
  }
  private func paste(_ c: Clip) {
    shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
  }
  private func group(_ name: String) {
    stopHover()
    act { shelf.changeScope(name) }
    focus = .find
  }
  private func stopHover() {
    hoverJob?.cancel()
    hoverJob = nil
    transient = nil
  }
  private func mouse(_ c: Clip, _ inside: Bool) {
    if !inside {
      if hover == c.id {
        hover = nil
        stopHover()
      }
      return
    }
    guard shelf.preview == nil, shelf.naming == nil, shelf.addTo == nil else { return }
    stopHover()
    shelf.navigating = false
    hover = c.id
    act { shelf.selected = c.id }
    if c.image && !shelf.reel {
      hoverJob = Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(520))
        if !Task.isCancelled && hover == c.id && shelf.selected == c.id && shelf.preview == nil {
          transient = c.id
        }
      }
    }
  }
  @ViewBuilder private func commands(_ c: Clip) -> some View {
    Button("只复制") { shelf.onPaste?(c, true) }
    Button("预览") {
      stopHover()
      act {
        shelf.selected = c.id
        shelf.preview = c.id
      }
    }
    Divider()
    Button(c.pinned ? "取消固定" : "固定在上方") { flag(c, star: false) }
    Button(c.starred ? "取消收藏" : "收藏") { flag(c, star: true) }
    Button(c.alias == nil ? "命名并收藏…" : "修改名称…") {
      stopHover()
      shelf.addTo = nil
      shelf.nickname = c.alias ?? ""
      shelf.naming = c.id
    }
    Menu("收藏分组") {
      ForEach(shelf.groups, id: \.self) { g in
        Button((c.folders.contains(g) ? "✓  " : "") + g) { shelf.toggleFolder(c.id, g) }
      }
      Button("新建分组…") {
        stopHover()
        shelf.naming = nil
        shelf.addTo = c.id
        shelf.folder = ""
      }
    }
    Divider()
    Button("删除此条…") {
      stopHover()
      removal = c.id
    }
  }
  private var top: some View {
    HStack(spacing: 12) {
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
          .foregroundStyle(muted)
        TextField("搜索文字、来源或分组", text: $shelf.query)
          .font(.system(size: 15, weight: .regular)).focused($focus, equals: .find)
          .textFieldStyle(.plain).onSubmit { shelf.choose() }
          .onChange(of: shelf.query) { _, _ in
            stopHover()
            shelf.preview = nil
            shelf.selected = shelf.found.first?.id
          }
        if !shelf.query.isEmpty {
          Button {
            shelf.query = ""
            focus = .find
          } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(muted)
          }
          .accessibilityLabel("清空搜索").buttonStyle(.plain)
        }
      }.padding(.horizontal, 14).frame(height: 40)
        .background(.primary.opacity(dark ? 0.09 : 0.056), in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.05), lineWidth: 0.65))
      ClearButton(shelf: shelf)
      if shelf.onCapture != nil {
        Button {
          shelf.onCapture?()
        } label: {
          Image(systemName: "viewfinder").font(.system(size: 19, weight: .medium)).frame(
            width: 38, height: 38
          )
          .background(GlassPill())
        }.buttonStyle(PressPaper()).help("区域截屏到剪贴板…").accessibilityLabel("区域截屏到剪贴板")
      }
      Menu {
        ForEach(ClipStyle.allCases) { item in
          Button {
            switchMode(item)
          } label: {
            Label(item.label, systemImage: shelf.style == item ? "checkmark" : item.symbol)
          }
        }
        Divider()
        Button(shelf.paused ? "开始记录新内容" : "暂停记录") { shelf.onToggle?() }
        ThemeMenu(shelf: shelf)

        Button("关闭面板") { shelf.onClose?() }
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(
          width: 24, height: 36
        ).contentShape(Rectangle())
      }.fixedSize().tint(muted).menuStyle(.borderlessButton).menuIndicator(.hidden)
        .accessibilityLabel("面板选项")
    }.padding(.horizontal, 16).padding(.top, 15).padding(.bottom, 12)
  }
  private func switchMode(_ style: ClipStyle) {
    stopHover()
    hover = nil
    shelf.preview = nil
    act { shelf.switchTo(style) }
    focus = .find
  }
  private func scope(_ name: String) -> some View {
    let on = shelf.scope == name
    return Button {
      group(name)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: names[name] ?? (on ? "folder.fill" : "folder"))
        Text(name).fontWeight(on ? .semibold : .medium).lineLimit(1)
      }.font(.system(size: 12.5))
        .fixedSize().foregroundStyle(on ? Color.primary : muted)
        .padding(.horizontal, 11).frame(height: 30)
        .background {
          if on {
            GlassPill().matchedGeometryEffect(id: "current", in: selection).shadow(
              color: .black.opacity(0.095), radius: 2, y: 1)
          }
        }.contentShape(Capsule())
    }.buttonStyle(PressPaper()).accessibilityAddTraits(on ? .isSelected : [])
  }
  private var filters: some View {
    HStack(spacing: 4) {
      HStack(spacing: 0) {
        ForEach(shelf.base, id: \.self) { scope($0) }
      }.padding(3).background(.primary.opacity(dark ? 0.085 : 0.06), in: Capsule())
      Spacer(minLength: 2)
      if shelf.board || shelf.reel {
        ScrollView(.horizontal) {
          HStack(spacing: 2) { ForEach(shelf.groups, id: \.self) { scope($0) } }
        }.scrollIndicators(.hidden).frame(height: 34)
      }
      Menu {
        if shelf.groups.isEmpty { Text("在条目菜单里新建分组") }
        ForEach(shelf.groups, id: \.self) { g in
          Button((g == shelf.scope ? "✓  " : "") + g) { group(g) }
        }
        if let id = shelf.selected {
          Divider()
          Button("为选中条目新建分组…") {
            shelf.naming = nil
            shelf.folder = ""
            shelf.addTo = id
          }
        }
      } label: {
        HStack(spacing: 5) {
          Image(systemName: "folder")
          Text(shelf.base.contains(shelf.scope) ? "分组" : shelf.scope).lineLimit(1).truncationMode(
            .middle)
          Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
        }.font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(shelf.base.contains(shelf.scope) ? muted : accent)
          .padding(.horizontal, 6).frame(maxWidth: 99, minHeight: 30)
      }.tint(shelf.base.contains(shelf.scope) ? muted : accent).menuStyle(.borderlessButton)
        .menuIndicator(.hidden).accessibilityLabel("选择收藏分组")
        .help(shelf.base.contains(shelf.scope) ? "收藏分组" : shelf.scope)
    }.padding(.horizontal, 16).padding(.bottom, 7)
  }
  @ViewBuilder private var editing: some View {
    if let id = shelf.naming {
      HStack {
        TextField("收藏名称，不改变原文", text: $shelf.nickname).textFieldStyle(.roundedBorder)
          .focused($focus, equals: .title).onSubmit { shelf.name(id) }
        Button("取消") { shelf.naming = nil }
        Button(shelf.nickname.isEmpty ? "清除名称" : "保存并收藏") { shelf.name(id) }.buttonStyle(
          .borderedProminent)
      }.padding(.horizontal, 16).padding(.vertical, 7).onAppear { focus = .title }
    } else if let id = shelf.addTo {
      HStack {
        TextField("收藏组名", text: $shelf.folder).textFieldStyle(.roundedBorder)
          .focused($focus, equals: .group).onSubmit { shelf.toggleFolder(id, shelf.folder) }
        Button("取消") { shelf.addTo = nil }
        Button("加入") { shelf.toggleFolder(id, shelf.folder) }.buttonStyle(.borderedProminent)
          .disabled(shelf.folder.isEmpty)
      }.padding(.horizontal, 16).padding(.vertical, 7).onAppear { focus = .group }
    }
  }
  private func hotKey(_ idx: Int) -> some View {
    Text("⌘" + String(idx + 1)).font(.system(size: 11, weight: .medium, design: .rounded))
      .monospacedDigit()
      .foregroundStyle(muted).frame(width: 31, height: 21).background(
        .primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
  }
  private func rowAction(_ c: Clip, star: Bool) -> some View {
    let on = star ? c.starred : c.pinned
    let title = star ? (on ? "取消收藏" : "收藏") : (on ? "取消固定" : "固定")
    return Button {
      flag(c, star: star)
    } label: {
      Image(systemName: (star ? "star" : "pin") + (on ? ".fill" : ""))
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(on ? accent : muted)
        .symbolEffect(.bounce, value: on && !reduce)
        .frame(width: 23, height: 30).contentShape(Rectangle())
    }.buttonStyle(PressPaper()).help(title).accessibilityLabel(title)
  }
  private func row(_ c: Clip, _ index: Int) -> some View {
    let on = shelf.selected == c.id
    return HStack(spacing: 4) {
      Button {
        paste(c)
      } label: {
        HStack(spacing: 9) {
          ClipThumbnail(clip: c).frame(width: 42)
          VStack(alignment: .leading, spacing: 4) {
            Text(c.title).font(
              .system(
                size: c.textFont == .monospaced ? 13 : 14, weight: .medium, design: c.textFont)
            )
            .lineLimit(1).truncationMode(.middle)
            HStack(spacing: 6) {
              Text(c.origin).lineLimit(1)
              Text("·").accessibilityHidden(true)
              TimelineView(.periodic(from: Date(), by: 60)) { tick in
                Text(c.relative(tick.date)).lineLimit(1)
              }
              if !c.folders.isEmpty { Text("·").accessibilityHidden(true) }
              if !c.folders.isEmpty {
                Text(c.folders.joined(separator: " / ")).lineLimit(1).truncationMode(.tail)
              }
            }.foregroundStyle(muted).font(.system(size: 11))
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 54).contentShape(
          Rectangle())
      }.buttonStyle(PressPaper()).accessibilityLabel("取用 " + c.title).accessibilityIdentifier(
        "pick." + c.id.uuidString)
      if on || hover == c.id {
        rowAction(c, star: false)
        rowAction(c, star: true)
      } else {
        if c.starred {
          Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(accent)
        }
        if index < 9 { hotKey(index) }
      }
      Menu {
        commands(c)
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(
          muted
        )
        .frame(width: 21, height: 30).contentShape(Rectangle())
      }.tint(muted).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("管理 " + c.title)
    }.padding(.horizontal, 9).frame(height: 55)
      .background {
        if on {
          RoundedRectangle(cornerRadius: 15, style: .continuous).fill(selectedSurface)
            .overlay(
              RoundedRectangle(cornerRadius: 15).strokeBorder(
                .primary.opacity(differentiate ? 0.55 : 0.055))
            )
            .shadow(color: .black.opacity(0.075), radius: 3, y: 1)
            .matchedGeometryEffect(id: "line", in: selection)
        }
      }.contentShape(Rectangle())
      .contextMenu { commands(c) }
      .onHover { mouse(c, $0) }
      .popover(
        isPresented: Binding(get: { transient == c.id }, set: { if !$0 { stopHover() } }),
        arrowEdge: .trailing
      ) {
        if let i = Thumbnails.shared.image(c, pixels: 780) {
          Image(nsImage: i).resizable().scaledToFit().frame(width: 325, height: 206).padding(7)
        }
      }
      .matchedGeometryEffect(id: c.id, in: paper)
  }
  private func ticket(_ c: Clip, _ index: Int, large: Bool = false, reel: Bool = false) -> some View
  {
    let selected = shelf.selected == c.id
    let hovered = (hover == c.id && !shelf.navigating)
    let angle = reduce || selected || large ? 0 : [-1.8, 1.45, -1.1, 1.8][index % 4]
    return Button {
      paste(c)
    } label: {
      Ticket(clip: c, index: index, selected: selected, large: large, reel: reel)
    }.buttonStyle(PressPaper()).accessibilityLabel("取用 " + c.title).accessibilityIdentifier(
      "pick." + c.id.uuidString
    )
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityHint(index < 9 ? "快捷键 Command " + String(index + 1) : "")
    .contextMenu { commands(c) }
    .onHover { mouse(c, $0) }
    .matchedGeometryEffect(id: c.id, in: paper)
    .rotationEffect(.degrees(angle))
    .offset(y: reduce ? 0 : hovered ? -3 : selected ? -1 : 0)
    .animation(spring, value: hovered)
    .popover(
      isPresented: Binding(get: { transient == c.id }, set: { if !$0 { stopHover() } }),
      arrowEdge: .bottom
    ) {
      if let thumb = Thumbnails.shared.image(c, pixels: 780) {
        Image(nsImage: thumb).resizable().scaledToFit().frame(width: 335, height: 211).padding(6)
      }
    }
  }
  private func chapter(_ label: String, count: Int, icon: String) -> some View {
    HStack(spacing: 6) {
      Image(systemName: icon).font(.system(size: 10.5, weight: .medium))
      Text(label).font(.system(size: 11.5, weight: .medium))
      Text(String(count)).font(.system(size: 11.5, design: .rounded)).monospacedDigit()
        .contentTransition(.numericText())
      Spacer()
    }.foregroundStyle(muted).padding(.horizontal, 21).frame(height: 19)
  }
  private func pinned(_ rows: [Clip]) -> some View {
    let width = CGFloat(rows.count == 2 ? 214 : 139)
    return VStack(spacing: 0) {
      chapter("固定", count: rows.count, icon: "pin.fill")
      if rows.count == 1, let c = rows.first {
        Button {
          paste(c)
        } label: {
          SingleTicket(c: c, selected: shelf.selected == c.id)
        }
        .buttonStyle(PressPaper()).accessibilityLabel("取用 " + c.title)
        .accessibilityIdentifier("pick." + c.id.uuidString)
        .contextMenu { commands(c) }.onHover { mouse(c, $0) }
        .matchedGeometryEffect(id: c.id, in: paper)
        .padding(.horizontal, 17).padding(.vertical, 8)
      } else {
        ScrollViewReader { proxy in
          ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
              ForEach(Array(rows.enumerated()), id: \.element.id) { i, c in
                ticket(c, i).frame(width: width).id(c.id)
              }
            }.padding(.horizontal, 17).padding(.vertical, 10)
          }.scrollIndicators(.hidden).frame(height: 118)
            .onChange(of: shelf.selected) { _, id in
              if shelf.navigating, let id, rows.contains(where: { $0.id == id }) {
                act { proxy.scrollTo(id) }
              }
            }
        }
      }
    }.padding(.top, 1).padding(.bottom, 2)
  }
  private func list(_ entries: [Clip]) -> some View {
    let fixed = entries.filter(\.pinned)
    let others = entries.filter { !$0.pinned }
    return VStack(spacing: 0) {
      if !fixed.isEmpty && (!others.isEmpty || fixed.count <= 3) { pinned(fixed) }
      if !others.isEmpty {
        if !fixed.isEmpty { chapter(shelf.scope, count: others.count, icon: "clock") }
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 2) {
              ForEach(Array(others.enumerated()), id: \.element.id) { idx, c in
                row(c, idx + fixed.count).id(c.id)
              }
            }.padding(.horizontal, 10).padding(.vertical, 6)
          }.scrollIndicators(.hidden)
            .onChange(of: shelf.selected) { _, v in
              if shelf.navigating, let v { act { proxy.scrollTo(v) } }
            }
            .onChange(of: shelf.scope) { _, _ in
              if let v = others.first?.id { proxy.scrollTo(v, anchor: .top) }
            }
        }
      } else if fixed.count > 3 {
        grid(entries, compact: true)
      } else {
        Spacer(minLength: 0)
      }
    }
  }
  private func grid(_ entries: [Clip], compact: Bool = false) -> some View {
    let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
    return ScrollViewReader { proxy in
      ScrollView {
        LazyVGrid(columns: cols, alignment: .leading, spacing: 15) {
          ForEach(Array(entries.enumerated()), id: \.element.id) { i, c in
            ticket(c, i, large: !compact).id(c.id)
          }
        }.padding(.horizontal, 18).padding(.vertical, 12)
      }.onChange(of: shelf.selected) { _, v in
        if shelf.navigating, let v { act { proxy.scrollTo(v) } }
      }
      .onChange(of: shelf.scope) { _, _ in
        if let v = entries.first?.id { proxy.scrollTo(v, anchor: .top) }
      }
    }.scrollIndicators(.hidden)
  }
  private func strip(_ entries: [Clip]) -> some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        LazyHStack(spacing: 14) {
          ForEach(Array(entries.enumerated()), id: \.element.id) { i, c in
            ticket(c, i, large: true, reel: true).frame(width: 226).id(c.id)
          }
        }.padding(.horizontal, 18).padding(.vertical, 9)
          .scrollTargetLayout()
      }.scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .onChange(of: shelf.selected) { _, v in
          if shelf.navigating, let v { act { proxy.scrollTo(v, anchor: .center) } }
        }
        .onChange(of: shelf.scope) { _, _ in
          if let v = entries.first?.id { proxy.scrollTo(v, anchor: .leading) }
        }
    }
  }
  private var nothing: some View {
    let activeFilter = !shelf.query.isEmpty || shelf.scope != "最近"
    return VStack(spacing: 12) {
      ZStack {
        RoundedRectangle(cornerRadius: 8).fill(Color(rgb: 0xd5c2ff).gradient).frame(
          width: 53, height: 42
        ).rotationEffect(.degrees(-16)).offset(x: -13, y: -5)
        RoundedRectangle(cornerRadius: 8).fill(Color(rgb: 0xffcd80).gradient).frame(
          width: 53, height: 42
        ).rotationEffect(.degrees(10)).offset(x: 10, y: -2)
        Image(systemName: activeFilter ? "magnifyingglass" : "square.on.square").font(
          .system(size: 19, weight: .medium)
        ).foregroundStyle(Color(rgb: 0x3e382d)).frame(width: 52, height: 42).background(
          Color.white, in: RoundedRectangle(cornerRadius: 8)
        ).shadow(color: .black.opacity(0.15), radius: 3, y: 2).offset(y: 7)
      }.padding(.bottom, 15).accessibilityHidden(true)
      Text(activeFilter ? "没有匹配项" : shelf.paused ? "还没开始记录" : "等你复制第一项").font(
        .system(size: 18, weight: .semibold))
      if activeFilter {
        Button("查看最近") {
          shelf.query = ""
          group("最近")
        }.buttonStyle(.borderless)
      } else if shelf.paused {
        Text("可以先浏览收藏，或只记录从现在起复制的内容。").font(.callout).foregroundStyle(muted)
        Button("开始记录") { shelf.onToggle?() }.buttonStyle(.borderedProminent).controlSize(.large)
      } else {
        Text("复制文字或截图后，就能在这里取回。").foregroundStyle(muted)
      }
    }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  private func bottom(_ count: Int) -> some View {
    HStack(spacing: 10) {
      Button {
        shelf.onToggle?()
      } label: {
        HStack(spacing: 5) {
          Circle().fill(shelf.paused ? Color.secondary : Color(rgb: dark ? 0x92ceb6 : 0x2c8662))
            .frame(width: 6, height: 6)
          Text(shelf.paused ? "已暂停" : String(count) + " 项")
            .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
            .contentTransition(.numericText())
        }.frame(height: 27).contentShape(Rectangle())
      }.buttonStyle(.plain).help(shelf.paused ? "开始记录" : "暂停记录")
        .accessibilityLabel(shelf.paused ? "开始记录" : "暂停记录")
      if !shelf.message.isEmpty {
        Text(shelf.message).foregroundStyle(accent).lineLimit(2)
      } else {
        HStack(spacing: 8) {
          if !shelf.reel { Text("空格预览") }
          Rectangle().fill(.secondary.opacity(0.45)).frame(width: 0.7, height: 10)
          Text(shelf.directTarget ? "单击粘贴 · ⌥ 只复制" : "单击复制")
        }.lineLimit(1)
      }
      Spacer(minLength: 2)
      HStack(spacing: 1) {
        ForEach(ClipStyle.allCases) { m in
          let on = m == shelf.style
          Button {
            switchMode(m)
          } label: {
            HStack(spacing: 4) {
              Image(systemName: m.symbol).font(.system(size: 12))
              if on {
                Text(m.label).font(.system(size: 11.5, weight: .medium)).transition(
                  .opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
              }
            }.foregroundStyle(on ? Color.primary : muted)
              .padding(.horizontal, on ? 10 : 7).frame(height: 26)
              .background { if on { GlassPill().matchedGeometryEffect(id: "view", in: toolbar) } }
              .contentShape(Capsule())
          }.buttonStyle(PressPaper()).help(m.label + "　" + ["⌘L", "⌘R", "⌘G"][m.rawValue])
            .accessibilityLabel(m.label).accessibilityAddTraits(on ? .isSelected : [])
        }
      }.padding(3).background(.primary.opacity(0.065), in: Capsule()).fixedSize()
    }.font(.system(size: 11.5)).foregroundStyle(muted)
      .padding(.horizontal, 17).padding(.vertical, 8)
      .overlay(alignment: .top) { Divider().opacity(0.52) }
  }
  private func peek(_ c: Clip) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        ClipThumbnail(clip: c)
        VStack(alignment: .leading, spacing: 4) {
          Text(c.alias ?? c.origin).font(.headline).lineLimit(1)
          Text(
            c.nature.name + " · "
              + ByteCountFormatter.string(fromByteCount: Int64(c.size), countStyle: .file)
          ).font(.caption).foregroundStyle(muted)
        }
        Spacer()
        rowAction(c, star: false)
        rowAction(c, star: true)
        Button {
          act { shelf.preview = nil }
        } label: {
          Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain).accessibilityLabel("关闭预览")
      }
      if let image = Thumbnails.shared.image(c, pixels: 1400) {
        Image(nsImage: image).resizable().scaledToFit().frame(
          maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          Text(c.text).font(.system(size: 17, design: c.textFont)).lineSpacing(5).frame(
            maxWidth: .infinity, alignment: .leading
          )
          .textSelection(.enabled).padding(18)
        }.background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
      }
      HStack {
        Text("方向键切换　·　Esc 返回").foregroundStyle(muted).font(.caption)
        Spacer()
        Button(shelf.directTarget ? "取用" : "复制") { paste(c) }.buttonStyle(.borderedProminent)
          .controlSize(.large)
      }
    }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(TicketSurface()).transition(
        reduce
          ? .identity
          : .asymmetric(insertion: .scale(scale: 0.91).combined(with: .opacity), removal: .opacity))
  }
  var body: some View {
    let entries = shelf.found
    let preview = entries.first { $0.id == shelf.preview }
    ZStack {
      VStack(spacing: 0) {
        top
        filters
        editing
        Group {
          if entries.isEmpty {
            nothing
          } else if shelf.board {
            grid(entries)
          } else if shelf.reel {
            strip(entries)
          } else {
            list(entries)
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        bottom(entries.count)
      }.allowsHitTesting(preview == nil).accessibilityHidden(preview != nil)
      if let c = preview { peek(c).zIndex(3) }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(TicketSurface())
    .overlay(
      RoundedRectangle(cornerRadius: 27, style: .continuous).strokeBorder(
        .primary.opacity(0.12), lineWidth: 0.7
      ).allowsHitTesting(false)
    )
    .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
    .tint(accent)
    .onAppear { focus = .find }
    .onChange(of: shelf.showID) { _, _ in
      stopHover()
      hover = nil
      focus = .find
    }
    .onChange(of: shelf.style) { _, _ in
      stopHover()
      shelf.preview = nil
      focus = .find
    }
    .onChange(of: shelf.preview) { _, v in
      stopHover()
      if v == nil { focus = .find }
    }
    .onChange(of: shelf.naming) { _, v in if v == nil { focus = .find } }
    .onChange(of: shelf.addTo) { _, v in if v == nil { focus = .find } }
    .animation(spring, value: shelf.preview)

    .alert(
      "取消收藏也会清除名称和分组",
      isPresented: Binding(
        get: { shelf.confirmUnstar != nil }, set: { if !$0 { shelf.confirmUnstar = nil } })
    ) {
      Button("取消收藏", role: .destructive) { if let id = shelf.confirmUnstar { shelf.star(id) } }
      Button("保留", role: .cancel) {}
    }
    .alert(
      "从历史与收藏删除此项？",
      isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } })
    ) {
      Button("删除", role: .destructive) {
        if let id = removal { shelf.change { $0.removeAll { $0.id == id } } }
      }
      Button("取消", role: .cancel) {}
    }
  }
}
