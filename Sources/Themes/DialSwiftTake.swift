import AppKit
import SwiftUI

enum TakeTheme {
  static let cherry = Color(red: 0.85, green: 0.205, blue: 0.155)
  static let coal = Color(red: 0.105, green: 0.109, blue: 0.123)
  static let ash = Color(red: 0.158, green: 0.17, blue: 0.191)
  static let yuzu = Color(red: 1, green: 0.795, blue: 0.208)
  static func tone(_ clip: Clip) -> Color {
    if let rgb = clip.colorSample { return Color(nsColor: rgb) }
    if clip.image { return Color(red: 0.395, green: 0.31, blue: 0.79) }
    if clip.isLink { return Color(red: 0.13, green: 0.37, blue: 0.84) }
    if code(clip) { return Color(red: 0.05, green: 0.45, blue: 0.34) }
    return cherry
  }
  static func code(_ c: Clip) -> Bool {
    ["ghostty", "xcode", "terminal", "code", "iterm", "终端"].contains(c.origin.lowercased())
      || c.text.contains("function(") || c.text.hasPrefix("git ") || c.text.contains("=>")
  }
  static func kind(_ c: Clip) -> String {
    if c.image { return "图片" }
    if c.isLink { return "链接" }
    if c.colorSample != nil { return "色值" }
    return code(c) ? "代码" : "文字"
  }
  static func symbol(_ c: Clip) -> String {
    if c.image { return "photo" }
    if c.isLink { return "link" }
    if c.colorSample != nil { return "paintpalette.fill" }
    return code(c) ? "chevron.left.forwardslash.chevron.right" : "text.alignleft"
  }
}

struct PreviewSurface: View {
  let c: Clip
  var wheel = false
  var body: some View {
    if let bytes = c.png, let img = NSImage(data: bytes) {
      Image(nsImage: img).resizable().scaledToFit()
        .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityLabel("图片预览")
    } else if let value = c.colorSample {
      VStack(spacing: 12) {
        RoundedRectangle(cornerRadius: 16).fill(Color(nsColor: value))
        Text(c.text).font(.system(size: 17, weight: .semibold, design: .monospaced))
      }
    } else {
      let code = TakeTheme.code(c)
      let glyphs = String(c.text.prefix(320))
      Text(glyphs)
        .font(
          .system(
            size: glyphs.count < 16 ? 20 : 14, weight: code ? .regular : .medium,
            design: code ? .monospaced : .default)
        )
        .lineLimit(wheel ? 4 : 7).lineSpacing(3).multilineTextAlignment(wheel ? .center : .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wheel ? .center : .leading)
        .minimumScaleFactor(0.78)
    }
  }
}

struct TakeList<Actions: View>: View {
  @Environment(\.colorScheme) private var scheme
  @ObservedObject var shelf: Shelf
  let entries: [Clip]
  @ViewBuilder var actions: (Clip) -> Actions
  private var focus: Clip? { entries.first(where: { $0.id == shelf.selected }) ?? entries.first }
  private var surface: Color { scheme == .dark ? Color(white: 0.16) : Color(white: 0.955) }
  var body: some View {
    HStack(spacing: 0) {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, clip in
              row(clip, idx).id(clip.id)
            }
          }.padding(.horizontal, 8).padding(.vertical, 7)
        }.onChange(of: shelf.selected) { _, id in if let id { proxy.scrollTo(id) } }
      }.frame(maxWidth: .infinity)
      if let clip = focus {
        VStack(alignment: .leading, spacing: 13) {
          HStack(spacing: 6) {
            Image(systemName: TakeTheme.symbol(clip)).foregroundStyle(TakeTheme.tone(clip))
            Text(TakeTheme.kind(clip)).font(.system(size: 12, weight: .medium))
            Spacer()
            Button {
              shelf.edit(clip.id) { $0.pinned.toggle() }
            } label: {
              Image(systemName: clip.pinned ? "pin.fill" : "pin").frame(width: 20, height: 20)
                .foregroundStyle(clip.pinned ? TakeTheme.cherry : Color.secondary)
            }.help(clip.pinned ? "取消固定 ⌘P" : "固定 ⌘P")
            Button {
              shelf.star(clip.id)
            } label: {
              Image(systemName: clip.starred ? "star.fill" : "star").frame(width: 20, height: 20)
                .foregroundStyle(clip.starred ? Color.orange : Color.secondary)
            }.help(clip.starred ? "取消收藏 ⌘D" : "收藏 ⌘D")
          }.font(.system(size: 14))
          Button {
            use(clip)
          } label: {
            PreviewSurface(c: clip).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(
              Rectangle())
          }.accessibilityLabel("取用当前项")
          VStack(alignment: .leading, spacing: 5) {
            if !clip.folders.isEmpty {
              Label(clip.folders.joined(separator: " · "), systemImage: "folder").lineLimit(1)
            }
            HStack {
              Text(clip.origin).lineLimit(1)
              Spacer(minLength: 5)
              Text(clip.when, style: .time)
            }
          }.font(.system(size: 11)).foregroundStyle(.secondary)
        }.buttonStyle(.plain).padding(15).frame(width: 211).background(
          surface, in: RoundedRectangle(cornerRadius: 14)
        ).padding(EdgeInsets(top: 7, leading: 1, bottom: 10, trailing: 10))
          .contextMenu { actions(clip) }
      }
    }
  }
  private func use(_ c: Clip) { shelf.onPaste?(c, NSEvent.modifierFlags.contains(.option)) }
  private func row(_ c: Clip, _ n: Int) -> some View {
    let on = c.id == focus?.id
    return HStack(spacing: 3) {
      Button {
        use(c)
      } label: {
        HStack(spacing: 10) {
          ZStack {
            if c.image {
              DialSwatch(item: c, large: true)
            } else if let rgb = c.colorSample {
              RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: rgb))
            } else {
              RoundedRectangle(cornerRadius: 8).fill(TakeTheme.tone(c).opacity(0.12))
              Image(systemName: TakeTheme.symbol(c)).font(.system(size: 14, weight: .medium))
                .foregroundStyle(TakeTheme.tone(c))
            }
          }.frame(width: 32, height: 31).clipShape(RoundedRectangle(cornerRadius: 7))
          VStack(alignment: .leading, spacing: 3) {
            Text(c.title).font(
              .system(
                size: 13, weight: .medium,
                design: TakeTheme.code(c) && c.alias == nil ? .monospaced : .default)
            ).lineLimit(1).truncationMode(.tail)
            HStack(spacing: 6) {
              Text(c.origin).lineLimit(1)
              if c.pinned { Image(systemName: "pin.fill").foregroundStyle(TakeTheme.cherry) }
              if c.starred { Image(systemName: "star.fill").foregroundStyle(.orange) }
            }.font(.system(size: 10.5)).foregroundStyle(.secondary)
          }
          Spacer(minLength: 0)
          if n < 9 {
            Text("⌘\(n+1)").foregroundStyle(.secondary).font(.system(size: 10, weight: .medium))
          }
        }.contentShape(Rectangle()).frame(maxWidth: .infinity).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel("取用 " + c.title)
      Menu {
        actions(c)
      } label: {
        Image(systemName: "ellipsis")
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
    }
    .padding(.horizontal, 9).frame(height: 44)
    .background(
      on
        ? (scheme == .dark ? Color(white: 0.25) : Color(red: 1, green: 0.92, blue: 0.89))
        : Color.clear, in: RoundedRectangle(cornerRadius: 9)
    )
    .contextMenu { actions(c) }.onHover { over in
      if over && shelf.addTo == nil && shelf.naming == nil { shelf.selected = c.id }
    }
  }
}
