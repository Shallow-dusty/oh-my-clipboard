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
      } else if shelf.managingGroups {
        GroupManager(shelf: shelf)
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
    .onChange(of: shelf.managingGroups) { _, active in
      pending?.cancel()
      hovered = nil
      if !active { focus = .search }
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
        TextField(tr(shelf.board ? .searchFavorites : .searchHistory), text: $shelf.query)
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
          .buttonStyle(GlassTool(stretch: false)).accessibilityLabel(tr(.clearSearch))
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
  // AppKit sizes a menu from its title even when the SwiftUI label has a maxWidth.
  // Measure the displayed prefix only, keeping the full name for menus and accessibility.
  private var filterLabel: String {
    if shelf.board && shelf.scope == "收藏" { return tr(.allFavorites) }
    return Shelf.scopeTitle(shelf.scope)
  }
  private var compactFilterLabel: String {
    let name = filterLabel
    guard shelf.currentGroup != nil else { return name }
    let limit: CGFloat = shelf.reel ? 136 : shelf.board ? 92 : 76
    let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    func fits(_ text: String) -> Bool {
      (text as NSString).size(withAttributes: [.font: font]).width <= limit
    }
    if fits(name) { return name }
    var short = ""
    for character in name {
      guard fits(short + String(character) + "…") else { break }
      short.append(character)
    }
    return short + "…"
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
        Divider()
        Button {
          shelf.openGroups()
        } label: {
          Label(tr(.groupManager), systemImage: "folder.badge.gearshape")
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
          Text(compactFilterLabel).lineLimit(1)
          Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        }.font(.system(size: 12, weight: .semibold))
      }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden).help(filterLabel)
        .accessibilityLabel(filterLabel)
      Text("\(shelf.found.count)").monospacedDigit().font(.system(size: 11)).foregroundStyle(
        .secondary)
      Button {
        shelf.openGroups()
      } label: {
        ViewThatFits(in: .horizontal) {
          Label(tr(.groupsButton), systemImage: "folder").fixedSize().padding(.horizontal, 7)
          Image(systemName: "folder").frame(width: 28)
        }.font(.system(size: 12, weight: .medium)).frame(height: 25)
      }.buttonStyle(GlassTool(selected: shelf.currentGroup != nil))
        .help(tr(.groupManager)).accessibilityLabel(tr(.groupManager))
        .accessibilityIdentifier("groups.manage")
      Spacer(minLength: 0)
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
          }.buttonStyle(GlassTool()).disabled(n == 0).accessibilityLabel(tr(.previousPage))
          Text("\(n+1) / \(count)").monospacedDigit().lineLimit(1).fixedSize()
          Button {
            shelf.turnPage(1)
          } label: {
            Image(systemName: "chevron.right")
          }.buttonStyle(GlassTool()).disabled(n + 1 >= count).accessibilityLabel(tr(.nextPage))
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
            .accessibilityLabel(tr(.filter, Shelf.scopeTitle(s)))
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
        TextField(tr(.nameField), text: $shelf.nickname).textFieldStyle(.roundedBorder).focused(
          $focus, equals: .edit
        ).onSubmit { shelf.name(id) }.help(tr(.nameTip))
        Button(
          tr(shelf.items.contains(where: { $0.id == id && $0.starred }) ? .save : .saveFavorite)
        ) { shelf.name(id) }.disabled(
          shelf.nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !shelf.items.contains(where: { $0.id == id && $0.starred }))
      } else if let id = shelf.addTo {
        TextField(tr(.newGroupField), text: $shelf.folder).textFieldStyle(.roundedBorder).focused(
          $focus, equals: .edit
        ).onSubmit { shelf.createAndAdd(id) }
        Button(tr(.createAndAdd)) { shelf.createAndAdd(id) }
      }
      Button(tr(.cancel)) { shelf.cancelEdits() }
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
          ? tr(.noMatch)
          : shelf.currentGroup != nil
            ? tr(.emptyGroup)
            : shelf.board
              ? tr(.emptyFavorites)
              : shelf.scope != "最近"
                ? tr(.emptyFilter) : shelf.paused ? tr(.paused) : tr(.emptyHistory)
      ).font(.headline)
      if shelf.currentGroup != nil && shelf.query.isEmpty {
        Text(tr(.emptyGroupHint)).font(.callout).foregroundStyle(.secondary)
          .multilineTextAlignment(.center).padding(.horizontal, 14)
        Button(tr(.allFavorites)) { shelf.filter("收藏") }.foregroundStyle(.tint)
      } else if !shelf.query.isEmpty || (!shelf.board && shelf.scope != "最近") {
        Button(tr(.clearFilter)) {
          let group = shelf.currentGroup
          shelf.query = ""
          shelf.filter(group ?? (shelf.board ? "收藏" : "最近"))
        }.foregroundStyle(.tint)
      } else if shelf.board {
        Text(tr(.favoriteHint)).foregroundStyle(.secondary)
      } else if !shelf.paused {
        Text(tr(.copyHint)).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  @ViewBuilder func actions(_ c: Clip) -> some View {
    Button {
      shelf.onPaste?(c, true)
    } label: {
      Label(tr(shelf.canPaste(c) ? .copyOnly : .copyToClipboard), systemImage: "doc.on.doc")
    }
    Button {
      shelf.selected = c.id
      shelf.preview = shelf.preview == c.id ? nil : c.id
    } label: {
      Label(
        tr(shelf.preview == c.id ? .closePreview : .previewItem),
        systemImage: shelf.preview == c.id ? "eye.slash" : "eye")
    }
    Divider()
    Button {
      shelf.pin(c.id)
    } label: {
      Label(tr(c.pinned ? .unpin : .pin), systemImage: c.pinned ? "pin.slash" : "pin")
    }
    if let group = shelf.currentGroup, c.folders.contains(group) {
      Button {
        shelf.setMembership(c.id, in: group, included: false)
      } label: {
        Label(tr(.removeFromGroup), systemImage: "folder.badge.minus")
      }
    }
    Button {
      shelf.requestFavorite(c.id)
    } label: {
      Label(c.favoriteAction, systemImage: c.starred ? "bookmark.slash" : "bookmark")
    }
    Button {
      shelf.nickname = c.alias ?? ""
      shelf.naming = c.id
    } label: {
      Label(c.nameAction, systemImage: "pencil")
    }
    Menu {
      if !shelf.groups.isEmpty {
        Text(tr(.multiGroup))
        ForEach(shelf.groups, id: \.self) { group in
          Toggle(
            Shelf.scopeTitle(group),
            isOn: Binding(
              get: { c.folders.contains(group) },
              set: { enabled in
                shelf.setMembership(c.id, in: group, included: enabled)
              }))
        }
        Divider()
      }
      Button {
        shelf.folder = ""
        shelf.addTo = c.id
      } label: {
        Label(tr(.newGroup), systemImage: "folder.badge.plus")
      }
      Button {
        shelf.openGroups()
      } label: {
        Label(tr(.groupManager), systemImage: "folder.badge.gearshape")
      }
    } label: {
      Label(tr(c.starred ? .manageGroups : .favoriteAndGroup), systemImage: "folder")
    }
    Menu {
      Text(tr(.shortcutScope))
      ForEach(1...9, id: \.self) { number in
        Button {
          shelf.reserve(c.id, at: number)
        } label: {
          if c.dialSlot == number {
            Label("⌘\(number)", systemImage: "checkmark")
          } else {
            Text(shelf.slotLabel(number))
          }
        }
      }
      if let n = c.dialSlot {
        Divider()
        Button(tr(.removeShortcut, n)) { shelf.reserve(c.id, at: nil) }
      }
    } label: {
      Label(tr(c.starred ? .assignShortcut : .favoriteAndAssign), systemImage: "keyboard")
    }
    Divider()
    Button(role: .destructive) {
      shelf.removeRequest(c.id)
    } label: {
      Label(tr(c.starred ? .deleteSaved : .deleteItem), systemImage: "trash")
    }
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
    .accessibilityLabel(c.title + " · " + c.displayOrigin)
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
            .accessibilityHint(i < 9 ? "⌘\(i+1)" : "")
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
    tr(shelf.sample ? .select : current.map(shelf.canPaste) == true ? .paste : .copy)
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
          Label(tr(.sample), systemImage: "play.circle").padding(.horizontal, 9).frame(height: 29)
        }.buttonStyle(GlassTool()).help(tr(.sampleTip))
      } else {
        Button {
          shelf.onToggle?()
        } label: {
          Label(
            tr(shelf.paused ? .resume : .pause),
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
        }.buttonStyle(GlassTool(selected: shelf.preview != nil)).help(
          tr(shelf.preview == nil ? .previewItem : .closePreview) + "  ⌘Y"
        )
        .accessibilityLabel(tr(.previewItem))
        Menu {
          actions(c)
        } label: {
          Image(systemName: "ellipsis.circle").font(.system(size: 14)).frame(width: 26, height: 28)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().modifier(MenuGleam())
          .accessibilityLabel(tr(.moreActions))
      }
      Menu {
        ThemeMenu(shelf: shelf)
        if shelf.theme == .glass {
          GlassStyleMenu(shelf: shelf)
        }
        if shelf.sample {
          LanguagePicker(shelf: shelf)
          Button(tr(.resetDemo)) { shelf.resetSamples() }
          Button(tr(.live)) { shelf.onLive?() }
        }
        Divider()
        Button(tr(.quit)) { shelf.onQuit?() }
      } label: {
        Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 26, height: 28)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().modifier(MenuGleam())
        .accessibilityLabel(tr(.settings))
      if current != nil {
        Divider().frame(height: 14).padding(.horizontal, 3)
        Button {
          shelf.choose(NSEvent.modifierFlags.contains(.option))
        } label: {
          HStack(spacing: 6) {
            Text(actionLabel).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.85)
            Image(systemName: "return").font(.system(size: 10, weight: .semibold))
          }.frame(width: 72, height: 29).contentShape(Capsule())
        }.buttonStyle(GlassTool(selected: true, raised: true))
          .disabled(shelf.editing)
          .help(current.map(shelf.canPaste) == true ? tr(.pasteTip) : tr(.copyToClipboard))
      }
    }.font(.system(size: 12)).padding(.horizontal, 13).frame(height: shelf.reel ? 37 : 43)
  }
}
