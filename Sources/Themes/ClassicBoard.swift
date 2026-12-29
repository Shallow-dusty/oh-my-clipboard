import AppKit
import SwiftUI

/// Keyboard and pointer access to the same collection as the transient list.
struct ClassicBoardView<Actions: View>: View {
  @ObservedObject var shelf: Shelf
  var entries: [Clip]
  @ViewBuilder var actions: (Clip) -> Actions
  private var ink: Color { Color(red: 0.103, green: 0.12, blue: 0.19) }
  private var background: Color { Color(red: 0.954, green: 0.946, blue: 0.928) }
  private var link: Color { Color(red: 0.205, green: 0.25, blue: 0.655) }

  func group(_ value: String) -> some View {
    let current = shelf.scope == value
    let icon =
      ["最近": "clock", "图片": "photo", Shelf.pinnedScope: "pin", "收藏": "bookmark"][value] ?? "folder"
    return Button {
      shelf.scope = value
      shelf.selected = shelf.found.first?.id
    } label: {
      HStack(spacing: 9) {
        Image(systemName: icon).frame(width: 17)
        Text(Shelf.scopeTitle(value)).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 0)
      }.padding(9).foregroundStyle(current ? ink : Color.white)
        .background(current ? background : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(current ? .isSelected : [])
  }
  @ViewBuilder private func tile(_ c: Clip, index: Int) -> some View {
    let active = c.id == shelf.selected
    Button {
      shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option))
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 5) {
          Text(c.alias ?? c.origin).lineLimit(1)
          Spacer(minLength: 0)
          if index < 9 { Text("⌘\(index+1)").font(.system(size: 11, design: .monospaced)) }
        }.font(.system(size: 11, weight: .medium)).foregroundStyle(link).padding(.bottom, 11)
        if c.image {
          ClassicSwatch(item: c, large: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          Text(String(c.text.prefix(400))).font(
            .system(
              size: 14, weight: .medium, design: c.text.hasPrefix("http") ? .monospaced : .default)
          )
          .lineSpacing(3).lineLimit(4).multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        HStack {
          Text(
            c.folders.isEmpty
              ? (c.image ? "图片" : c.alias == nil ? "文字" : c.origin)
              : c.folders.joined(separator: " · ")
          )
          .lineLimit(1)
          Spacer(minLength: 0)
          Color.clear.frame(width: 66, height: 1)
        }.padding(.top, 8).font(.system(size: 11)).foregroundStyle(ink.opacity(0.66))
      }.foregroundStyle(ink).padding(12).frame(height: 160)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
          RoundedRectangle(cornerRadius: 9).strokeBorder(
            active ? link : ink.opacity(0.12), lineWidth: active ? 2 : 1)
        }
        .contentShape(Rectangle())
    }.buttonStyle(.plain).contextMenu { actions(c) }.accessibilityLabel(c.title)
      .overlay(alignment: .bottomTrailing) {
        ItemActions(shelf: shelf, clip: c, compact: true) { actions(c) }.environment(
          \.colorScheme, .light
        ).padding(8)
      }
      .revealActionsOnHover()
      .onHover { inside in
        if inside && shelf.naming == nil && shelf.addTo == nil { shelf.selected = c.id }
      }
      .id(c.id)
  }
  var body: some View {
    HStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(shelf.base, id: \.self) { group($0) }
          if !shelf.groups.isEmpty {
            Text("收藏分组").font(.caption).foregroundStyle(.white.opacity(0.69))
              .padding(.top, 20).padding(.leading, 9)
            ForEach(shelf.groups, id: \.self) { group($0) }
          }
        }.padding(10)
      }.frame(width: 143).background(ink)
      if entries.isEmpty {
        VStack(spacing: 10) {
          Image(systemName: "tray").font(.title)
          Text(shelf.query.isEmpty ? "这个分类里还没有内容" : "没有匹配项").font(.headline)
          Button("查看最近") {
            shelf.scope = "最近"
            shelf.query = ""
          }.buttonStyle(.plain).foregroundStyle(link)
        }.foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { reader in
          ScrollView {
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(minimum: 20), spacing: 9), count: 3),
              spacing: 9
            ) {
              ForEach(Array(entries.enumerated()), id: \.element.id) { i, item in
                tile(item, index: i)
              }
            }.padding(12)
          }.onChange(of: shelf.selected) { _, value in if let value { reader.scrollTo(value) } }
        }
      }
    }.background(background).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
