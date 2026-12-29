import AppKit
import SwiftUI

struct DialSwatch: View {
  let item: Clip
  var large = false
  var body: some View {
    if let bytes = item.png, let image = NSImage(data: bytes) {
      Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
    } else if large {
      Text(String(item.text.prefix(350))).font(.system(size: 16, design: .serif)).lineLimit(7)
        .multilineTextAlignment(.leading).padding(10).frame(
          maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } else {
      Image(
        systemName: item.text.starts(with: "https://")
          ? "link" : item.text.contains("\n") ? "text.alignleft" : "textformat"
      ).font(.system(size: 16)).foregroundStyle(.secondary)
    }
  }
}
struct DialPanelView: View {
  @ObservedObject var shelf: Shelf
  @FocusState private var focus: Bool
  @State var removal: UUID?

  @ViewBuilder func actions(_ c: Clip) -> some View {
    Button("只复制") { shelf.onPaste?(c, true) }
    Button(c.alias == nil ? "命名并收藏…" : "修改名称…") {
      shelf.addTo = nil
      shelf.nickname = c.alias ?? ""
      shelf.naming = c.id
    }
    Divider()
    Button(c.pinned ? "取消置顶" : "置顶") { shelf.edit(c.id) { $0.pinned.toggle() } }
    Button(c.starred ? "取消收藏并移出分组" : "收藏") { shelf.requestFavorite(c.id) }
    Menu("收藏分组") {
      ForEach(shelf.groups, id: \.self) { g in
        Button((c.folders.contains(g) ? "✓  " : "") + g) { shelf.toggleFolder(c.id, g) }
      }
      Button("新建分组…") {
        shelf.naming = nil
        shelf.addTo = c.id
        shelf.folder = ""
      }
    }
    Menu("设为转盘快捷位并收藏") {
      ForEach(1...9, id: \.self) { n in
        let taken = shelf.items.first(where: { $0.dialSlot == n })
        Button(
          (taken?.id == c.id ? "✓  " : "") + "⌘" + String(n)
            + (taken.map { "　" + String($0.title.prefix(10)) } ?? "")
        ) {
          shelf.reserve(c.id, at: n)
        }
      }
      if c.dialSlot != nil {
        Divider()
        Button("释放快捷位，保留收藏") { shelf.reserve(c.id, at: nil) }
      }
    }
    Divider()
    Button("删除此条…") { removal = c.id }
  }
  @Environment(\.colorScheme) var scheme
  private var panelBG: Color {
    shelf.board
      ? TakeTheme.coal
      : shelf.reel ? Color(white: 0.09) : scheme == .dark ? Color(white: 0.114) : .white
  }
  private var titleBar: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(
        .secondary)
      TextField("内容、来源或分组", text: $shelf.query).textFieldStyle(.plain).font(.system(size: 15))
        .focused($focus).onSubmit { shelf.choose() }.onChange(of: shelf.query) { _, _ in
          shelf.filter(shelf.scope)
        }
      if !shelf.query.isEmpty {
        Button {
          shelf.query = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }.accessibilityLabel("清除筛选")
      }
      HStack(spacing: 2) {
        ForEach(ClipStyle.allCases) { style in
          let on = shelf.style == style
          Button {
            shelf.switchTo(style)
          } label: {
            Image(systemName: style.symbol).font(.system(size: 13, weight: .medium)).frame(
              width: 32, height: 28
            )
            .foregroundStyle(on ? (shelf.board ? TakeTheme.coal : Color.white) : Color.secondary)
            .background(
              on
                ? (shelf.board
                  ? TakeTheme.yuzu
                  : shelf.reel || scheme == .dark ? TakeTheme.cherry : Color.primary) : Color.clear,
              in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
          }.help(style.label).accessibilityLabel(style.label)
        }
      }
      Divider().frame(height: 18)
      Button {
        shelf.onCapture?()
      } label: {
        Image(systemName: "camera.viewfinder").font(.system(size: 17)).frame(width: 26, height: 26)
      }
      .help("区域截屏到剪贴板").accessibilityLabel("区域截屏到剪贴板")
    }.buttonStyle(.plain).frame(height: 51).padding(.horizontal, 16)
  }
  private var modes: some View {
    HStack(spacing: 7) {
      ForEach(shelf.base, id: \.self) { name in
        let current = shelf.scope == name
        Button {
          shelf.filter(name)
        } label: {
          Text(Shelf.scopeTitle(name)).font(
            .system(size: 12, weight: current ? .semibold : .regular)
          ).padding(
            .horizontal, 9
          ).padding(.vertical, 5)
            .foregroundStyle(current ? (shelf.reel ? .white : TakeTheme.cherry) : Color.secondary)
            .background(
              current ? TakeTheme.cherry.opacity(shelf.reel ? 0.75 : 0.11) : Color.clear,
              in: Capsule()
            )
            .contentShape(Rectangle())
        }
      }
      Spacer()
      if !shelf.groups.isEmpty {
        Menu {
          ForEach(shelf.groups, id: \.self) { g in Button(g) { shelf.filter(g) } }
        } label: {
          Label(shelf.groups.contains(shelf.scope) ? shelf.scope : "分组", systemImage: "folder")
            .lineLimit(1)
        }.menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true).frame(
          maxWidth: 115, alignment: .trailing)
      }
    }.frame(height: 38).buttonStyle(.plain).padding(.horizontal, 10)
  }
  private func film(_ entries: [Clip]) -> some View {
    ScrollViewReader { reader in
      ScrollView(.horizontal) {
        LazyHStack(spacing: 9) {
          ForEach(Array(entries.enumerated()), id: \.element.id) { n, c in
            let active = c.id == shelf.selected
            Button {
              shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                  Text(String(format: "%02d", n + 1)).foregroundStyle(
                    active ? TakeTheme.yuzu : Color.secondary)
                  Rectangle().fill(.gray.opacity(0.4)).frame(height: 1)
                  Color.clear.frame(width: 66, height: 1)
                }.font(.system(size: 11, design: .monospaced))
                PreviewSurface(c: c).padding(8).frame(width: 180, height: 136)
                  .background(Color(white: 0.155)).clipShape(RoundedRectangle(cornerRadius: 4))
                  .overlay(
                    RoundedRectangle(cornerRadius: 4).strokeBorder(
                      active ? TakeTheme.yuzu : .clear, lineWidth: 1.5))
                HStack {
                  Text(c.alias ?? c.origin).lineLimit(1)
                  Spacer()
                  if n < 9 { Text("⌘\(n+1)").foregroundStyle(.secondary) }
                }.font(.caption)
              }.padding(5).frame(width: 190).contentShape(Rectangle())
            }.buttonStyle(.plain).contextMenu { actions(c) }
              .overlay(alignment: .topTrailing) {
                ItemActions(shelf: shelf, clip: c, compact: true) { actions(c) }.padding(
                  .trailing, 4)
              }
              .revealActionsOnHover()
              .onHover { inView in
                if inView && shelf.naming == nil && shelf.addTo == nil { shelf.selected = c.id }
              }.id(c.id)
          }
        }.padding(.horizontal, 12)
      }.onChange(of: shelf.selected) { _, id in if let id { reader.scrollTo(id) } }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      titleBar
      Divider()
      if !shelf.board { modes }
      if let id = shelf.naming {
        HStack {
          TextField("收藏名称，不改变粘贴内容", text: $shelf.nickname).onSubmit { shelf.name(id) }
          Button("取消") { shelf.naming = nil }
          Button(shelf.nickname.isEmpty ? "清除名称" : "保存并收藏") { shelf.name(id) }
        }.padding(10)
      }
      if shelf.addTo != nil {
        HStack {
          TextField("收藏组名", text: $shelf.folder).onSubmit {
            if let id = shelf.addTo { shelf.toggleFolder(id, shelf.folder) }
          }
          Button("取消") { shelf.addTo = nil }
          Button("加入") { if let id = shelf.addTo { shelf.toggleFolder(id, shelf.folder) } }
        }.padding(10)
      }
      let entries = shelf.found
      if shelf.board {
        DialBoardView(shelf: shelf, entries: entries) { c in actions(c) }
      } else if entries.isEmpty {
        VStack(spacing: 12) {
          Image(systemName: "clipboard").font(.largeTitle).foregroundStyle(.secondary)
          Text(shelf.paused ? "记录已暂停" : shelf.query.isEmpty ? "还没有内容" : "没有匹配项").font(.headline)
          if shelf.paused {
            Button("开始记录新复制的内容") { shelf.onToggle?() }
          } else if !shelf.query.isEmpty || shelf.scope != "最近" {
            Button("查看最近") {
              shelf.scope = "最近"
              shelf.query = ""
            }
          } else {
            Text("复制文字或截图后，在这里取回。").foregroundStyle(.secondary)
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        if shelf.reel {
          film(entries)
        } else {
          TakeList(shelf: shelf, entries: entries) { c in actions(c) }
        }
      }
      Divider()
      HStack(spacing: 12) {
        Button {
          shelf.onToggle?()
        } label: {
          HStack(spacing: 5) {
            Circle().fill(shelf.paused ? Color.gray : Color.green).frame(width: 7, height: 7)
            Text(shelf.paused ? "继续记录" : "暂停记录")
          }
        }.buttonStyle(.plain)
        Text(shelf.message.isEmpty ? shelf.feedback : shelf.message).foregroundStyle(.secondary)
          .lineLimit(2)
        Spacer()
        ClearButton(shelf: shelf)
        Text(shelf.board ? "⌘1–9　取本页" : "\(entries.count) 项　·　⌘1–9").foregroundStyle(.secondary)
        Menu {
          ThemeMenu(shelf: shelf)

          Button("关闭面板") { shelf.onClose?() }
        } label: {
          Image(systemName: "ellipsis.circle")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      }.padding(.horizontal, 14).frame(height: 36).font(.system(size: 11))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).background(panelBG)
    .environment(\.colorScheme, shelf.board || shelf.reel ? .dark : scheme)
    .onAppear { focus = true }
    .onChange(of: shelf.showID) { _, _ in focus = true }
    .onChange(of: shelf.style) { _, _ in
      shelf.preview = nil
      shelf.filter(shelf.scope)
    }

    .alert(
      "从历史和收藏中删除此项？",
      isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } })
    ) {
      Button("删除", role: .destructive) {
        if let id = removal { shelf.change { $0.removeAll { $0.id == id } } }
      }
      Button("取消", role: .cancel) {}
    }
  }
}
