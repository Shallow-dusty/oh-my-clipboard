import AppKit
import SwiftUI

struct PanelView: View {
  @ObservedObject var shelf: Shelf
  @FocusState private var focus: Field?
  enum Field { case search, edit }
  @Environment(\.accessibilityReduceMotion) var reduced
  var motion: Animation? { reduced ? nil : .spring(response: 0.29, dampingFraction: 0.86) }
  var current: Clip? { shelf.found.first { $0.id == shelf.selected } }
  @State private var hovered: UUID?
  @State private var pending: Task<Void, Never>?

  var body: some View {
    Surface(clear: shelf.clearGlass, theme: shelf.welcome ? .glass : shelf.theme) {
      if shelf.welcome {
        Welcome(shelf: shelf)
      } else {
        VStack(spacing: 0) {
          header
          Divider().padding(.horizontal, 16)
          if shelf.editing && !shelf.confirming { editor } else { filters }
          if shelf.found.isEmpty {
            empty
          } else if shelf.reel {
            film.transition(.opacity)
          } else if shelf.board {
            if shelf.boardLayout == .wheel {
              DialBoardView(shelf: shelf) { c in actions(c) }
            } else {
              board.transition(.opacity)
            }
          } else {
            list.transition(.opacity)
          }
          Divider().padding(.horizontal, 16)
          footer
        }.buttonStyle(.plain)
      }
    }
    .onChange(of: shelf.showID, initial: true) { _, _ in
      hovered = nil
      if !shelf.welcome { focus = .search }
    }
    .onChange(of: shelf.query) { _, _ in
      shelf.filter(shelf.scope)
      shelf.preview = nil
    }
    .onChange(of: shelf.style) { _, _ in
      pending?.cancel()
      hovered = nil
      shelf.preview = nil
      focus = .search
    }
    .onChange(of: shelf.clearGlass) { _, _ in refreshPreview() }
    .onChange(of: shelf.theme) { _, _ in refreshPreview() }
    .onChange(of: shelf.scope) { _, _ in shelf.preview = nil }
    .onChange(of: shelf.editing) { _, active in
      shelf.preview = nil
      focus = !active ? .search : (shelf.addTo != nil || shelf.naming != nil ? .edit : nil)
    }
    .onChange(of: shelf.selected) { _, value in
      if shelf.preview != nil { shelf.preview = value }
    }
    .onChange(of: shelf.preview) { _, id in shelf.onReveal?(shelf.items.first { $0.id == id }) }
  }
  private func refreshPreview() {
    guard let id = shelf.preview, let clip = shelf.items.first(where: { $0.id == id }) else {
      return
    }
    shelf.onReveal?(clip)
  }
  var header: some View {
    HStack(spacing: 12) {
      HStack(spacing: 9) {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 17, weight: .medium))
          .foregroundStyle(shelf.query.isEmpty ? Color.secondary : shelf.theme.accent)
        TextField(shelf.board ? "搜索收藏" : "搜索剪贴板", text: $shelf.query)
          .textFieldStyle(.plain).font(.system(size: 16)).focused($focus, equals: .search)
          .disabled(shelf.editing).onSubmit { shelf.choose() }
        if !shelf.query.isEmpty {
          Button {
            shelf.query = ""
            focus = .search
          } label: {
            Image(systemName: "xmark.circle.fill").font(.system(size: 14)).frame(
              width: 24, height: 24)
          }
          .buttonStyle(GlassTool(stretch: false)).accessibilityLabel("清除搜索")
          .transition(
            reduced ? .opacity : .scale(scale: 0.42, anchor: .trailing).combined(with: .opacity))
        }
      }
      .padding(.leading, 13).padding(.trailing, 7).frame(height: 35)
      .background { GlassTrack() }
      .overlay(
        RoundedRectangle(cornerRadius: shelf.theme.controlRadius + 3, style: .continuous)
          .strokeBorder(
            shelf.theme.accent.opacity(focus == .search && !shelf.query.isEmpty ? 0.64 : 0),
            lineWidth: 1.2
          ).allowsHitTesting(false)
      )
      .animation(motion, value: shelf.query.isEmpty)
      GlassSwitcher(shelf: shelf)
    }.padding(.horizontal, 14).padding(.top, 8).frame(height: shelf.reel ? 55 : 59)
  }
  var filters: some View {
    HStack(spacing: 5) {
      Menu {
        ForEach(shelf.board ? ["收藏"] : shelf.base, id: \.self) { s in
          Button {
            shelf.filter(s)
          } label: {
            Label(Shelf.scopeTitle(s), systemImage: shelf.scope == s ? "checkmark" : "circle")
          }
        }
        if !shelf.groups.isEmpty {
          Divider()
          ForEach(shelf.groups, id: \.self) { g in
            Button {
              shelf.filter(g)
            } label: {
              Label(Shelf.scopeTitle(g), systemImage: shelf.scope == g ? "checkmark" : "folder")
            }
          }
        }
      } label: {
        HStack(spacing: 4) {
          Text(
            shelf.board && shelf.scope == "收藏"
              ? "全部收藏"
              : shelf.scope == "最近" ? "全部记录" : String(Shelf.scopeTitle(shelf.scope).prefix(8))
          ).lineLimit(1)
          Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        }.font(.system(size: 12, weight: .semibold))
      }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
      Text("\(shelf.found.count)").monospacedDigit().font(.system(size: 11)).foregroundStyle(
        .secondary)
      Spacer()
      if shelf.board {
        BoardLayoutControl(shelf: shelf)
        let n = shelf.page(in: shelf.dial)
        let count = (shelf.dial.count + 8) / 9
        if count > 1 {
          Divider().frame(height: 14)
          Button {
            shelf.turnPage(-1)
          } label: {
            Image(systemName: "chevron.left")
          }.buttonStyle(GlassTool()).disabled(n == 0).accessibilityLabel("上一页")
          Text("\(n+1) / \(count)").monospacedDigit()
          Button {
            shelf.turnPage(1)
          } label: {
            Image(systemName: "chevron.right")
          }.buttonStyle(GlassTool()).disabled(n + 1 >= count).accessibilityLabel("下一页")
        }
      } else {
        ForEach(["图片", "链接", Shelf.pinnedScope], id: \.self) { s in
          Button {
            shelf.filter(shelf.scope == s ? "最近" : s)
          } label: {
            Image(systemName: s == "图片" ? "photo" : s == "链接" ? "link" : "pin")
              .font(.system(size: 13, weight: .medium)).frame(width: 31, height: 26)
              .symbolVariant(shelf.scope == s ? .fill : .none)
          }.buttonStyle(GlassTool(selected: shelf.scope == s)).help(Shelf.scopeTitle(s))
            .accessibilityAddTraits(shelf.scope == s ? .isSelected : [])
            .accessibilityLabel("筛选" + Shelf.scopeTitle(s))
        }
      }
      Divider().frame(height: 14)
      ClearButton(shelf: shelf)
    }.foregroundStyle(.secondary).frame(height: shelf.reel ? 32 : 36).padding(.leading, 19).padding(
      .trailing, 10)
  }
  @ViewBuilder var editor: some View {
    HStack(spacing: 10) {
      if let id = shelf.naming {
        TextField("收藏名称", text: $shelf.nickname).textFieldStyle(.roundedBorder).focused(
          $focus, equals: .edit
        ).onSubmit { shelf.name(id) }
        Button("保存") { shelf.name(id) }
      } else if let id = shelf.addTo {
        TextField("新建分组", text: $shelf.folder).textFieldStyle(.roundedBorder).focused(
          $focus, equals: .edit
        ).onSubmit { shelf.toggleFolder(id, shelf.folder) }
        Button("加入") { shelf.toggleFolder(id, shelf.folder) }
      }
      Button("取消") { shelf.cancelEdits() }
    }.padding(.horizontal, 17).frame(height: shelf.reel ? 32 : 36)
  }
  var empty: some View {
    VStack(spacing: 10) {
      Image(
        systemName: shelf.query.isEmpty
          ? (shelf.board ? "bookmark" : "clipboard") : "magnifyingglass"
      ).font(.system(size: 32, weight: .light)).foregroundStyle(.secondary)
      Text(
        !shelf.query.isEmpty
          ? "没有找到匹配项"
          : shelf.board
            ? "还没有收藏" : shelf.scope != "最近" ? "暂无此类记录" : shelf.paused ? "记录已暂停" : "还没有复制内容"
      ).font(.headline)
      if !shelf.query.isEmpty || shelf.groups.contains(shelf.scope)
        || (!shelf.board && shelf.scope != "最近")
      {
        Button("清除筛选") {
          shelf.query = ""
          shelf.filter(shelf.board ? "收藏" : "最近")
        }.foregroundStyle(.tint)
      } else if shelf.board {
        Text("点记录旁的书签即可收藏。").foregroundStyle(.secondary)
      } else if !shelf.paused {
        Text("新复制的文字和截图会出现在这里。").foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  @ViewBuilder func actions(_ c: Clip) -> some View {
    Button("只复制") { shelf.onPaste?(c, true) }
    Button("快速查看") {
      shelf.selected = c.id
      shelf.preview = c.id
    }
    Divider()
    Button(c.pinned ? "取消置顶" : "置顶") { shelf.edit(c.id) { $0.pinned.toggle() } }
    Button(c.starred ? "取消收藏并移出分组" : "收藏") { shelf.requestFavorite(c.id) }
    Button("命名并收藏…") {
      shelf.nickname = c.alias ?? ""
      shelf.naming = c.id
    }
    Menu("收藏分组") {
      ForEach(shelf.groups, id: \.self) { g in
        Button((c.folders.contains(g) ? "✓  " : "") + Shelf.scopeTitle(g)) {
          shelf.toggleFolder(c.id, g)
        }
      }
      Button("新建分组…") {
        shelf.folder = ""
        shelf.addTo = c.id
      }
    }
    Menu("设为收藏快捷位") {
      ForEach(1...9, id: \.self) { n in
        Button((c.dialSlot == n ? "✓  " : "") + "⌘\(n)") { shelf.reserve(c.id, at: n) }
      }
      if c.dialSlot != nil { Button("释放快捷位") { shelf.reserve(c.id, at: nil) } }
    }
    Divider()
    Button("删除…", role: .destructive) { shelf.removeRequest(c.id) }
  }
  func entry<V: View>(_ c: Clip, @ViewBuilder content: () -> V) -> some View {
    Button {
      shelf.selected = c.id
      shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
    } label: {
      content().contentShape(Rectangle())
    }
    .buttonStyle(SoftPress()).disabled(shelf.editing)
    .contextMenu { actions(c) }
    .accessibilityLabel(c.title + "，" + c.origin)
    .onHover { inside in
      if inside && !shelf.editing {
        hovered = c.id
        shelf.selected = c.id
        pending?.cancel()
        if c.image && shelf.style == .list {
          pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(460))
            if !Task.isCancelled && hovered == c.id && shelf.selected == c.id && !shelf.editing {
              shelf.preview = c.id
            }
          }
        }
      } else if hovered == c.id {
        hovered = nil
        pending?.cancel()
        if !shelf.reel && shelf.preview == c.id { shelf.preview = nil }
      }
    }
  }
  func hotkey(_ n: Int) -> some View {
    Text(n < 9 ? "⌘\(n+1)" : "").id(n).font(.system(size: 11, weight: .medium)).monospacedDigit()
      .foregroundStyle(shelf.theme == .darkroom ? shelf.theme.accent : Color.secondary)
  }
  func tools(_ c: Clip, compact: Bool = false, shortcut: Int? = nil) -> some View {
    ItemActions(shelf: shelf, clip: c, compact: compact, shortcut: shortcut) { actions(c) }
  }
  var list: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(spacing: 1) {
          ForEach(Array(shelf.found.enumerated()), id: \.element.id) { i, c in
            let active = c.id == shelf.selected
            HStack(spacing: 3) {
              entry(c) {
                HStack(spacing: 10) {
                  Mark(c: c)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).foregroundStyle(
                      shelf.theme == .darkroom && active ? shelf.theme.accent : Color.primary
                    ).lineLimit(1).truncationMode(c.isLink ? .middle : .tail)
                      .font(
                        .system(
                          size: 13.5, weight: .medium, design: c.code ? .monospaced : .default))
                    Text(c.hint).font(
                      .system(
                        size: shelf.theme == .darkroom ? 11 : 11.5,
                        design: shelf.theme.secondaryDesign)
                    )
                    .foregroundStyle(
                      shelf.theme == .ticket ? Color(rgb: 0x625344) : Color.secondary
                    ).lineLimit(1)
                  }.frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.leading, 11).padding(.trailing, 4).frame(height: 49)
              }
              tools(c, shortcut: i < 9 ? i + 1 : nil).padding(.trailing, 6)
            }.background { RecordTile(clip: c, selected: active, radius: 13, row: true) }
              .revealActionsOnHover()
              .id(c.id)
          }
        }.padding(.horizontal, 9).padding(.bottom, 5)
      }.onChange(of: shelf.selected) { _, id in if let id, hovered != id { reader.scrollTo(id) } }
        .onAppear {
          if let id = shelf.selected, id != shelf.found.first?.id { reader.scrollTo(id) }
        }
    }
  }
  var film: some View {
    ScrollViewReader { reader in
      ScrollView(.horizontal) {
        LazyHStack(spacing: FilmLayout.gap) {
          ForEach(Array(shelf.found.enumerated()), id: \.element.id) { i, c in
            entry(c) {
              FilmTile(
                clip: c, selected: shelf.selected == c.id, hovered: hovered == c.id)
            }
            .accessibilityHint(i < 9 ? "⌘\(i+1) 取用" : "")
            .overlay(alignment: .bottomTrailing) { tools(c, compact: true).offset(y: 4) }
            .revealActionsOnHover()
            .id(c.id)
          }
        }.scrollTargetLayout().frame(height: FilmLayout.stripHeight)
      }
      .scrollIndicators(.never)
      .background {
        if shelf.theme == .darkroom { FilmPerforations().padding(.horizontal, 10) }
      }
      .contentMargins(.horizontal, FilmLayout.inset, for: .scrollContent)
      .scrollTargetBehavior(.viewAligned)
      .frame(minHeight: 0, maxHeight: .infinity)
      .onChange(of: shelf.selected) { _, id in
        if let id, hovered != id { reader.scrollTo(id) }
      }
      .onAppear {
        if let id = shelf.selected, id != shelf.found.first?.id { reader.scrollTo(id) }
      }
    }
  }
  var board: some View {
    let all = shelf.dial
    let start = shelf.page(in: all) * 9
    return LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8
    ) {
      ForEach(0..<9, id: \.self) { i in
        if all.indices.contains(start + i), let c = all[start + i] {
          VStack(spacing: 0) {
            entry(c) {
              Group {
                if c.image {
                  ClipPicture(clip: c, pixels: 360) { photo in
                    GeometryReader { g in
                      Image(nsImage: photo).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped().clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                  }
                } else {
                  HStack(spacing: 6) {
                    Mark(c: c)
                    Text(c.title).lineLimit(3).multilineTextAlignment(.leading)
                      .font(
                        .system(size: 12, weight: .medium, design: c.code ? .monospaced : .default)
                      )
                      .frame(maxWidth: .infinity, alignment: .leading)
                  }.padding(.horizontal, 3)
                }
              }.frame(maxWidth: .infinity).frame(height: 60)
            }
            HStack(spacing: 2) {
              hotkey(i)
              Spacer(minLength: 0)
              tools(c, compact: true)
            }.padding(.leading, 6).padding(.trailing, 2).frame(height: 28)
          }.padding(5).frame(maxWidth: .infinity).frame(height: 98)
            .background { RecordTile(clip: c, selected: shelf.selected == c.id, radius: 15) }
            .revealActionsOnHover()
            .id("slot-\(start+i)-\(c.id)")
        } else {
          Text("⌘\(i+1)").foregroundStyle(.tertiary).frame(maxWidth: .infinity).frame(height: 98)
            .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 15))
        }
      }
    }.id(all.map { $0?.id }).padding(.horizontal, 13).frame(maxHeight: .infinity, alignment: .top)
  }
  private var actionLabel: String {
    if shelf.sample { return "选取" }
    return shelf.feedback.hasPrefix("单击粘贴") ? "粘贴" : "复制"
  }
  var footer: some View {
    HStack(spacing: 6) {
      if !shelf.message.isEmpty {
        Text(shelf.message).foregroundStyle(.red).lineLimit(1).help(shelf.message)
      } else if !shelf.notice.isEmpty {
        Label(shelf.notice, systemImage: "checkmark.circle.fill").lineLimit(1)
      } else if shelf.sample {
        Button {
          shelf.onLive?()
        } label: {
          Label("示例模式", systemImage: "play.circle").padding(.horizontal, 9).frame(height: 29)
        }.buttonStyle(GlassTool()).help("切换到实际使用")
      } else {
        Button {
          shelf.onToggle?()
        } label: {
          Label(
            shelf.paused ? "开始记录" : "暂停记录",
            systemImage: shelf.paused ? "play.circle.fill" : "pause.circle"
          )
          .contentTransition(reduced ? .identity : .symbolEffect(.replace))
          .padding(.horizontal, 9).frame(height: 29)
        }.buttonStyle(GlassTool(selected: shelf.paused))
      }
      Spacer(minLength: 0)
      if let c = current {
        Button {
          shelf.preview = shelf.preview == nil ? c.id : nil
        } label: {
          Image(systemName: "eye").font(.system(size: 14)).frame(width: 31, height: 29)
        }.buttonStyle(GlassTool(selected: shelf.preview != nil)).help("快速查看  ⌘Y")
          .accessibilityLabel("快速查看")
        Menu {
          actions(c)
        } label: {
          Image(systemName: "ellipsis.circle").font(.system(size: 14)).frame(width: 26, height: 28)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().modifier(MenuGleam())
          .accessibilityLabel("更多操作")
      }
      Menu {
        ThemeMenu(shelf: shelf)
        if shelf.theme == .glass {
          Button(shelf.clearGlass ? "使用标准玻璃" : "使用清透玻璃") { shelf.clearGlass.toggle() }
        }
        if shelf.sample {
          Button("还原示例") { shelf.resetSamples() }
          Button("开始使用…") { shelf.onLive?() }
        }
        Divider()
        Button("退出 OhMyClipboard") { shelf.onQuit?() }
      } label: {
        Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 26, height: 28)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().modifier(MenuGleam())
        .accessibilityLabel("设置")
      if current != nil {
        Divider().frame(height: 14).padding(.horizontal, 3)
        Button {
          shelf.choose(NSEvent.modifierFlags.contains(.option))
        } label: {
          HStack(spacing: 6) {
            Text(actionLabel).fontWeight(.semibold)
            Image(systemName: "return").font(.system(size: 10, weight: .semibold))
          }.frame(width: 72, height: 29).contentShape(Capsule())
        }.buttonStyle(GlassTool(selected: true, raised: true))
          .disabled(shelf.editing)
          .help("取用选中内容 · ⌥ 点击只复制")
      }
    }.font(.system(size: 12)).padding(.horizontal, 13).frame(height: shelf.reel ? 37 : 43)
  }
}
