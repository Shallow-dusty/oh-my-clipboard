import AppKit
import SwiftUI

struct ClassicSwatch: View {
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
struct ClassicPanelView: View {
  @ObservedObject var shelf: Shelf
  @FocusState private var focus: Bool
  @State var removal: UUID?
  @State var hoverTask: Task<Void, Never>?
  @ViewBuilder func actions(_ c: Clip) -> some View {
    Button("只复制") { shelf.onPaste?(c, true) }
    Button(c.alias == nil ? "命名并收藏…" : "修改名称…") {
      shelf.addTo = nil
      shelf.nickname = c.alias ?? ""
      shelf.naming = c.id
    }
    Divider()
    Button(c.pinned ? "取消固定" : "固定到顶部") { shelf.edit(c.id) { $0.pinned.toggle() } }
    Button(c.starred ? "取消收藏并移出分组" : "收藏") {
      shelf.edit(c.id) { item in
        item.starred.toggle()
        if !item.starred {
          item.folders = []
          item.alias = nil
        }
      }
    }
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
    Divider()
    Button("删除此条…") { removal = c.id }
  }
  @ViewBuilder func cell(_ c: Clip) -> some View {
    let active = shelf.selected == c.id
    HStack(spacing: 4) {
      Button {
        shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
      } label: {
        if shelf.reel {
          VStack(alignment: .leading, spacing: 8) {
            ClassicSwatch(item: c, large: true).frame(width: 166, height: 141).background(
              .quaternary.opacity(0.58)
            ).clipShape(RoundedRectangle(cornerRadius: 5))
            HStack {
              Text(c.origin).lineLimit(1)
              Spacer()
              flags(c)
            }.font(.caption)
          }.frame(width: 166)
        } else {
          HStack(spacing: 12) {
            ClassicSwatch(item: c).frame(width: 43, height: 35).background(
              .quaternary.opacity(0.52)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 3) {
              Text(c.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
              HStack {
                Text(c.origin).lineLimit(1)
                Text(c.when, style: .time)
                if !c.folders.isEmpty { Text(c.folders.joined(separator: " · ")).lineLimit(1) }
              }.foregroundStyle(.secondary).font(.caption)
            }
            Spacer(minLength: 1)
            flags(c)
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
      }.buttonStyle(.plain).accessibilityLabel("粘贴 " + c.title)
      if !shelf.reel {
        Menu {
          actions(c)
        } label: {
          Image(systemName: "ellipsis")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
      }
    }
    .padding(.horizontal, 9).padding(.vertical, 7).background(
      active ? Color.accentColor.opacity(0.17) : Color.clear, in: RoundedRectangle(cornerRadius: 8)
    )
    .contextMenu { actions(c) }
    .onHover { inside in
      if inside && shelf.addTo == nil {
        shelf.selected = c.id
        hoverTask?.cancel()
        if c.image && !shelf.reel {
          hoverTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 380_000_000)
            if !Task.isCancelled && !shelf.reel && shelf.selected == c.id { shelf.preview = c.id }
          }
        }
      } else {
        if shelf.selected == c.id { hoverTask?.cancel() }
        if shelf.preview == c.id { shelf.preview = nil }
      }
    }
    .popover(
      isPresented: Binding(get: { shelf.preview == c.id }, set: { if !$0 { shelf.preview = nil } }),
      arrowEdge: .trailing
    ) {
      ClassicSwatch(item: c, large: true).frame(width: 330, height: 225).padding(6)
        .allowsHitTesting(false)
    }.id(c.id)
  }
  @ViewBuilder func flags(_ c: Clip) -> some View {
    if c.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary) }
    if c.starred { Image(systemName: "star.fill").font(.caption).foregroundStyle(Color.orange) }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("搜索内容或来源", text: $shelf.query).textFieldStyle(.plain).font(.system(size: 15))
          .focused($focus)
          .onSubmit { shelf.choose() }.onChange(of: shelf.query) { _, _ in
            shelf.selected = shelf.found.first?.id
          }
        if !shelf.query.isEmpty {
          Button {
            shelf.query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }.buttonStyle(.plain)
        }
        if !shelf.board {
          Menu(shelf.scope) {
            ForEach(shelf.base + shelf.groups, id: \.self) { name in
              Button(name) {
                shelf.scope = name
                shelf.selected = shelf.found.first?.id
              }
            }
          }.fixedSize().frame(maxWidth: 108)
        }
        Menu {
          ForEach(ClipStyle.allCases) { item in
            Button {
              shelf.switchTo(item)
            } label: {
              Label(item.label, systemImage: shelf.style == item ? "checkmark" : item.symbol)
            }
          }
        } label: {
          Image(systemName: shelf.style.symbol)
        }
        .menuStyle(.borderlessButton).fixedSize()
        .help("切换列表、胶片和收藏板").accessibilityLabel("切换视图")
      }.padding(13)
      Divider()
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
        ClassicBoardView(shelf: shelf, entries: entries) { c in actions(c) }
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
        ScrollViewReader { reader in
          ScrollView(shelf.reel ? .horizontal : .vertical) {
            if shelf.reel {
              LazyHStack(spacing: 5) { ForEach(entries) { cell($0) } }.padding(8)
            } else {
              LazyVStack(spacing: 1) {
                ForEach(entries) { c in
                  if c.pinned && entries.first?.id == c.id { divider("固定") }
                  if !c.pinned && entries.first?.pinned == true
                    && entries.first(where: { !$0.pinned })?.id == c.id
                  {
                    divider(shelf.scope)
                  }
                  cell(c)
                }
              }.padding(6)
            }
          }.onChange(of: shelf.selected) { _, v in if let v { reader.scrollTo(v) } }
        }
      }
      Divider()
      HStack {
        Button(shelf.paused ? "继续记录" : "暂停") { shelf.onToggle?() }.buttonStyle(.plain)
        Text(shelf.message.isEmpty ? "\(entries.count) 项 · ⌥ 点按只复制" : shelf.message).font(.caption)
          .foregroundStyle(.secondary).lineLimit(2)
        Spacer()
        ClearButton(shelf: shelf)
        if shelf.board { Text("⌘1–9  取用").font(.caption).foregroundStyle(.secondary) }
        Menu {
          ThemeMenu(shelf: shelf)

          Button("关闭面板") { shelf.onClose?() }
        } label: {
          Image(systemName: "ellipsis.circle")
        }.menuStyle(.borderlessButton).fixedSize()
      }.padding(.horizontal, 13).padding(.vertical, 9)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity).background(.regularMaterial)
    .onAppear { focus = true }
    .onChange(of: shelf.showID) { _, _ in focus = true }
    .onChange(of: shelf.style) { _, _ in
      shelf.preview = nil
      hoverTask?.cancel()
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
  func divider(_ title: String) -> some View {
    Text(title).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(
      .vertical, 5
    ).frame(maxWidth: .infinity, alignment: .leading)
  }
}
