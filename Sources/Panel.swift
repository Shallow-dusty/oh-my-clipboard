import AppKit
import SwiftUI

struct PanelView: View {
  @ObservedObject var shelf: Shelf
  @FocusState private var focus: Field?
  enum Field { case search, edit }
  @Namespace private var tab
  @Environment(\.accessibilityReduceMotion) var reduced
  var motion: Animation? { reduced ? nil : .spring(response: 0.29, dampingFraction: 0.86) }
  var current: Clip? { shelf.found.first { $0.id == shelf.selected } }
  @State private var hovered: UUID?
  @State private var pending: Task<Void, Never>?

  var body: some View {
    Surface(clear: shelf.clearGlass) {
      if shelf.welcome {
        Welcome(shelf: shelf)
      } else {
        VStack(spacing: 0) {
          header
          Divider().padding(.horizontal, 16)
          if shelf.editing && shelf.pendingClear == nil { editor } else { filters }
          if shelf.found.isEmpty {
            empty
          } else if shelf.reel {
            film.transition(.opacity)
          } else if shelf.board {
            board.transition(.opacity)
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
    .onChange(of: shelf.clearGlass) { _, _ in shelf.preview = nil }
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
  var header: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium)).foregroundStyle(
        .secondary)
      TextField(shelf.board ? "搜索收藏" : "搜索剪贴板", text: $shelf.query)
        .textFieldStyle(.plain).font(.system(size: 18)).focused($focus, equals: .search)
        .disabled(shelf.editing).onSubmit { shelf.choose() }
      if !shelf.query.isEmpty {
        Button {
          shelf.query = ""
          focus = .search
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(.system(size: 15))
        }
        .accessibilityLabel("清除搜索").transition(.scale.combined(with: .opacity))
      }
      HStack(spacing: 0) {
        ForEach(ClipStyle.allCases) { style in
          let active = style == shelf.style
          Button {
            shelf.cancelEdits()
            withAnimation(motion) { shelf.switchTo(style) }
          } label: {
            Image(systemName: style.symbol).font(.system(size: 14, weight: .medium))
              .symbolVariant(active && style == .board ? .fill : .none)
              .foregroundStyle(active ? Color.primary : Color.secondary)
              .frame(width: 37, height: 27).background {
                if active {
                  Capsule().fill(.background.opacity(0.72)).shadow(
                    color: .black.opacity(0.11), radius: 2, y: 1
                  ).matchedGeometryEffect(id: "mode", in: tab)
                }
              }.contentShape(Capsule())
          }.help(style.label).accessibilityLabel(style.label).accessibilityAddTraits(
            active ? .isSelected : [])
        }
      }.padding(3).background(.primary.opacity(0.065), in: Capsule())
    }.padding(.leading, 19).padding(.trailing, 13).frame(height: 59)
      .animation(motion, value: shelf.query.isEmpty)
  }
  var filters: some View {
    HStack(spacing: 8) {
      Menu {
        ForEach(shelf.board ? ["收藏"] : shelf.base, id: \.self) { s in
          Button {
            shelf.filter(s)
          } label: {
            Label(s, systemImage: shelf.scope == s ? "checkmark" : "circle")
          }
        }
        if !shelf.groups.isEmpty {
          Divider()
          ForEach(shelf.groups, id: \.self) { g in
            Button {
              shelf.filter(g)
            } label: {
              Label(g, systemImage: shelf.scope == g ? "checkmark" : "folder")
            }
          }
        }
      } label: {
        HStack(spacing: 4) {
          Text(
            shelf.board && shelf.scope == "收藏"
              ? "全部收藏" : shelf.scope == "最近" ? "全部记录" : String(shelf.scope.prefix(8))
          ).lineLimit(1)
          Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        }.font(.system(size: 12, weight: .semibold))
      }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
      Text("\(shelf.found.count)").monospacedDigit().font(.system(size: 11)).foregroundStyle(
        .secondary)
      Spacer()
      if shelf.board {
        let n = shelf.page(in: shelf.dial)
        let count = (shelf.dial.count + 8) / 9
        if count > 1 {
          Button {
            shelf.turnPage(-1)
          } label: {
            Image(systemName: "chevron.left")
          }.disabled(n == 0).accessibilityLabel("上一页")
          Text("\(n+1) / \(count)").monospacedDigit()
          Button {
            shelf.turnPage(1)
          } label: {
            Image(systemName: "chevron.right")
          }.disabled(n + 1 >= count).accessibilityLabel("下一页")
        }
      } else {
        ForEach(["图片", "链接", "固定"], id: \.self) { s in
          Button {
            shelf.filter(shelf.scope == s ? "最近" : s)
          } label: {
            Image(systemName: s == "图片" ? "photo" : s == "链接" ? "link" : "pin")
              .font(.system(size: 13, weight: .medium)).frame(width: 25, height: 24)
              .foregroundStyle(shelf.scope == s ? Color.accentColor : Color.secondary)
              .background(
                shelf.scope == s ? Color.accentColor.opacity(0.13) : .clear, in: Capsule())
          }.help(s).accessibilityLabel("筛选" + s)
        }
      }
      Divider().frame(height: 14)
      ClearButton(shelf: shelf)
    }.foregroundStyle(.secondary).frame(height: 36).padding(.leading, 19).padding(.trailing, 10)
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
      } else {
        Text("删除这条记录和收藏副本？").font(.callout)
        Spacer()
        Button("删除", role: .destructive) {
          let id = shelf.prompt
          if shelf.change({ list in list.removeAll { c in c.id == id }
          }) {
            shelf.cancelEdits()
          }
        }.foregroundStyle(.red)
      }
      Button("取消") { shelf.cancelEdits() }
    }.padding(.horizontal, 17).frame(height: 36)
  }
  var empty: some View {
    VStack(spacing: 10) {
      Image(
        systemName: shelf.query.isEmpty ? (shelf.board ? "star" : "clipboard") : "magnifyingglass"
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
        Text("右键点按一条记录，选择「收藏」。").foregroundStyle(.secondary)
      } else if !shelf.paused {
        Text("新复制的文字和截图会出现在这里。").foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  @ViewBuilder func actions(_ c: Clip) -> some View {
    Button("只复制") { shelf.onPaste?(c, true) }
    Button("快速查看") { shelf.preview = c.id }
    Divider()
    Button(c.pinned ? "取消固定" : "固定到顶部") { shelf.edit(c.id) { $0.pinned.toggle() } }
    Button(c.starred ? "取消收藏并移出分组" : "收藏") { shelf.star(c.id) }
    Button("命名并收藏…") {
      shelf.nickname = c.alias ?? ""
      shelf.naming = c.id
    }
    Menu("收藏分组") {
      ForEach(shelf.groups, id: \.self) { g in
        Button((c.folders.contains(g) ? "✓  " : "") + g) { shelf.toggleFolder(c.id, g) }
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
    Button("删除…", role: .destructive) { shelf.prompt = c.id }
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
        if c.image && !shelf.board {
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
        if shelf.preview == c.id { shelf.preview = nil }
      }
    }
  }
  func hotkey(_ n: Int) -> some View {
    Text(n < 9 ? "⌘\(n+1)" : "").id(n).font(.system(size: 11, weight: .medium)).monospacedDigit()
      .foregroundStyle(.secondary)
  }
  func flags(_ c: Clip) -> some View {
    HStack(spacing: 6) {
      if c.pinned {
        Image(systemName: "pin.fill").foregroundStyle(.orange).rotationEffect(.degrees(35))
      }
      if c.starred && !c.pinned { Image(systemName: "star.fill").foregroundStyle(.yellow) }
    }.font(.system(size: 11))
  }
  var list: some View {
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(spacing: 1) {
          ForEach(Array(shelf.found.enumerated()), id: \.element.id) { i, c in
            let active = c.id == shelf.selected
            entry(c) {
              HStack(spacing: 10) {
                Mark(c: c)
                VStack(alignment: .leading, spacing: 2) {
                  Text(c.title).lineLimit(1).truncationMode(c.isLink ? .middle : .tail)
                    .font(
                      .system(size: 13.5, weight: .medium, design: c.code ? .monospaced : .default))
                  Text(c.hint).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                flags(c)
                hotkey(i).frame(width: 25)
              }.padding(.horizontal, 11).frame(height: 49)
                .background(
                  active ? Color.accentColor.opacity(shelf.clearGlass ? 0.38 : 0.16) : .clear,
                  in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            }.id(c.id)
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
        LazyHStack(spacing: 12) {
          ForEach(Array(shelf.found.enumerated()), id: \.element.id) { i, c in
            entry(c) {
              VStack(spacing: 8) {
                ContentPreview(c: c).padding(c.image ? 2 : 10).frame(width: 181, height: 132)
                  .background(.background.opacity(0.35), in: RoundedRectangle(cornerRadius: 14))
                  .overlay(
                    RoundedRectangle(cornerRadius: 14).strokeBorder(
                      shelf.selected == c.id ? Color.accentColor : .clear, lineWidth: 2))
                HStack {
                  flags(c)
                  Text(c.alias ?? c.origin).lineLimit(1)
                  Spacer()
                  hotkey(i)
                }.font(.callout).padding(.horizontal, 5)
              }.frame(width: 181)
            }.id(c.id)
          }
        }.padding(.horizontal, 16)
      }.onChange(of: shelf.selected) { _, id in if let id, hovered != id { reader.scrollTo(id) } }
        .onAppear { if let id = shelf.selected { reader.scrollTo(id) } }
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
          entry(c) {
            VStack(alignment: .leading, spacing: 5) {
              HStack {
                Mark(c: c)
                Spacer()
                flags(c)
                hotkey(i)
              }
              Text(c.title).lineLimit(2).multilineTextAlignment(.leading).font(
                .system(size: 13, weight: .medium))
              Spacer(minLength: 0)
            }.padding(11).frame(maxWidth: .infinity).frame(height: 98)
              .background(.background.opacity(0.31), in: RoundedRectangle(cornerRadius: 15))
              .overlay(
                RoundedRectangle(cornerRadius: 15).strokeBorder(
                  shelf.selected == c.id ? Color.accentColor : .clear, lineWidth: 2))
          }.id("slot-\(start+i)-\(c.id)").accessibilityValue("⌘\(i+1)")
        } else {
          Text("⌘\(i+1)").foregroundStyle(.tertiary).frame(maxWidth: .infinity).frame(height: 98)
            .background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 15))
        }
      }
    }.id(all.map { $0?.id }).padding(.horizontal, 13).frame(maxHeight: .infinity, alignment: .top)
  }
  var footer: some View {
    HStack(spacing: 10) {
      if !shelf.message.isEmpty {
        Text(shelf.message).foregroundStyle(.red).lineLimit(1)
      } else if !shelf.notice.isEmpty {
        Label(shelf.notice, systemImage: "checkmark.circle.fill").foregroundStyle(.tint).lineLimit(
          1)
      } else if shelf.sample {
        Button {
          shelf.onLive?()
        } label: {
          Label("示例模式", systemImage: "play.circle")
        }.help("切换到实际使用")
      } else {
        Button {
          shelf.onToggle?()
        } label: {
          Label(
            shelf.paused ? "开始记录" : "暂停记录",
            systemImage: shelf.paused ? "play.circle" : "pause.circle")
        }
      }
      Spacer(minLength: 3)
      if let c = current {
        Button {
          shelf.preview = shelf.preview == nil ? c.id : nil
        } label: {
          Image(systemName: "eye")
        }.help("快速查看  ⌘Y").accessibilityLabel("快速查看")
        Menu {
          actions(c)
        } label: {
          Image(systemName: "ellipsis.circle")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("更多操作")
        Divider().frame(height: 13)
        Text(shelf.sample ? "选取" : (shelf.feedback.hasPrefix("单击粘贴") ? "粘贴" : "复制"))
        Image(systemName: "return").font(.system(size: 11, weight: .semibold))
      }
      if !shelf.sample {
        Divider().frame(height: 13)
        Button {
          shelf.onCapture?()
        } label: {
          Image(systemName: "camera.viewfinder")
        }.help("区域截屏").accessibilityLabel("区域截屏")
      }
      Menu {
        ThemeMenu(shelf: shelf)
        Button(shelf.clearGlass ? "使用标准玻璃" : "使用清透玻璃") { shelf.clearGlass.toggle() }
        if shelf.sample {
          Button("还原示例") { shelf.resetSamples() }
          Button("开始使用…") { shelf.onLive?() }
        }
        Divider()
        Button("退出 OhMyClipboard") { shelf.onQuit?() }
      } label: {
        Image(systemName: "gearshape")
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("设置")
    }.font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 19).frame(height: 41)
  }
}
