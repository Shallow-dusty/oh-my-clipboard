import AppKit
import SwiftUI

struct Surface<Content: View>: View {
  let clear: Bool
  let theme: PasteTheme
  @ViewBuilder var content: () -> Content
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.accessibilityReduceTransparency) private var solid
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.colorScheme) private var scheme
  private let outline = RoundedRectangle(cornerRadius: 25, style: .continuous)
  var body: some View {
    let opaque = solid || contrast == .increased
    let dark = clear && !opaque || scheme == .dark
    let appearance =
      theme == .glass
      ? (clear && !opaque ? ColorScheme.dark : scheme) : (theme == .darkroom ? .dark : .light)
    content().frame(maxWidth: .infinity, maxHeight: .infinity)
      .shadow(
        color: theme == .glass && clear && !opaque ? .black.opacity(0.25) : .clear, radius: 1,
        y: 0.5
      )
      .background {
        if theme != .glass {
          PanelMaterial(theme: theme, opaque: opaque)
        } else if opaque {
          outline.fill(Color(nsColor: .windowBackgroundColor))
        } else if clear {
          outline.fill(
            LinearGradient(
              colors: [
                Color(white: 0.075).opacity(0.26), Color(white: 0.04).opacity(0.42),
                Color(white: 0.02).opacity(0.34),
              ], startPoint: .top, endPoint: .bottom)
          )
          .glassEffect(.clear, in: outline)
          .background { TranslucentBackdrop().opacity(0.57).clipShape(outline) }
        } else {
          outline.fill(.clear).glassEffect(.regular, in: outline)
        }
      }
      .overlay {
        if theme != .glass {
          MaterialRim(theme: theme, highContrast: contrast == .increased)
        } else if opaque {
          outline.strokeBorder(.primary.opacity(0.40), lineWidth: 1).allowsHitTesting(false)
        } else {
          ZStack {
            outline.strokeBorder(
              LinearGradient(
                stops: [
                  .init(color: .white.opacity(dark ? 0.63 : 0.96), location: 0),
                  .init(color: .white.opacity(dark ? 0.13 : 0.40), location: 0.28),
                  .init(color: .black.opacity(0.10), location: 0.6),
                  .init(color: .white.opacity(dark ? 0.44 : 0.92), location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            outline.inset(by: 1.2).strokeBorder(.white.opacity(dark ? 0.055 : 0.14), lineWidth: 1.4)
            outline.inset(by: 0.5).strokeBorder(.black.opacity(0.10), lineWidth: 0.45)
            if !reduced { EdgeGlint().allowsHitTesting(false).accessibilityHidden(true) }
          }.allowsHitTesting(false)
        }
      }
      .clipShape(outline)
      .tint(theme == .glass ? nil : theme.accent)
      .environment(\.clipboardTheme, theme)
      .environment(\.colorScheme, appearance)
  }
}

struct SoftPress: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.opacity(configuration.isPressed ? 0.88 : 1)
      .scaleEffect(configuration.isPressed && !reduced ? 0.987 : 1)
      .animation(
        reduced ? nil : .spring(response: 0.21, dampingFraction: 0.74),
        value: configuration.isPressed)
  }
}

@MainActor private enum SourceIcons {
  static let cache = NSCache<NSString, NSImage>()
  static func icon(_ bundle: String?) -> NSImage? {
    guard let bundle else { return nil }
    if let hit = cache.object(forKey: bundle as NSString) { return hit }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
      return nil
    }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    icon.size = NSSize(width: 36, height: 36)
    cache.setObject(icon, forKey: bundle as NSString)
    return icon
  }
}

struct Mark: View {
  let c: Clip
  var body: some View {
    Group {
      if c.image {
        ClipPicture(clip: c, pixels: 96) { img in
          Image(nsImage: img).resizable().scaledToFill().frame(width: 34, height: 27).clipShape(
            RoundedRectangle(cornerRadius: 6))
        }
      } else if let color = c.colorSample {
        RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: color).gradient).frame(
          width: 28, height: 28
        ).overlay(
          RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
      } else if let icon = SourceIcons.icon(c.bundleID) {
        Image(nsImage: icon).resizable().scaledToFit().frame(width: 33, height: 33)
      } else {
        Image(systemName: c.isLink ? "link" : "doc.text").font(.system(size: 19)).foregroundStyle(
          .secondary)
      }
    }.frame(width: 36, height: 34)
  }
}

struct ContentPreview: View {
  @Environment(\.clipboardTheme) private var theme

  let c: Clip
  var detail = false
  var body: some View {
    if c.image {
      ClipPicture(clip: c, pixels: detail ? 1440 : 400) { image in
        Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 8))
      }
    } else if let color = c.colorSample {
      RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: color)).overlay(
        Text(c.text).font(.system(size: detail ? 23 : 13, weight: .semibold, design: .monospaced))
          .foregroundStyle(.white).shadow(radius: 4))
    } else {
      Text(String(c.text.prefix(detail ? 16000 : 240)))
        .font(.system(size: detail ? 15 : 13, design: c.code ? .monospaced : .default))
        .foregroundStyle(c.isLink ? theme.accent : .primary).multilineTextAlignment(.leading)
        .lineSpacing(3)
        .lineLimit(detail ? nil : 5).frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
extension Clip {
  var hint: String {
    let minutes = max(0, Int(-when.timeIntervalSinceNow / 60))
    let ago =
      minutes < 1
      ? "刚刚"
      : minutes < 60
        ? "\(minutes) 分钟前"
        : minutes < 1440 ? "\(minutes/60) 小时前" : when.formatted(.dateTime.month().day())
    return origin + " · " + ago
  }
}
struct DetailView: View {
  let item: Clip
  let clear: Bool
  let theme: PasteTheme
  var body: some View {
    Surface(clear: clear, theme: theme) {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Mark(c: item)
          Text(item.alias ?? item.origin).font(.headline).lineLimit(1)
          Spacer()
          Text(ByteCountFormatter.string(fromByteCount: Int64(item.size), countStyle: .file))
            .foregroundStyle(.secondary).font(.caption)
        }
        if item.image || item.colorSample != nil {
          ContentPreview(c: item, detail: true).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView { ContentPreview(c: item, detail: true) }
        }
      }.padding(17)
    }
  }
}
struct Welcome: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    VStack(spacing: 15) {
      Image(systemName: "clipboard").font(.system(size: 36, weight: .light)).foregroundStyle(.tint)
      Text("OhMyClipboard").font(.title2.bold())
      Text("在输入处按 ⌃⌘V，点一下取回文字或截图。").font(.body)
      Text("开始记录会注册快捷键，收集之后复制的内容。\n普通历史退出即清空。置顶与收藏以明文保存在本机。\n默认只复制，可从菜单栏开启单击自动粘贴。")
        .multilineTextAlignment(.center).lineSpacing(3).font(.callout).foregroundStyle(.secondary)
      HStack(spacing: 12) {
        Button("退出") { shelf.onQuit?() }
        Button("仅查看收藏") { shelf.onAccept?(false) }
        Button("开始记录") { shelf.onAccept?(true) }.buttonStyle(.glassProminent)
      }.controlSize(.large).buttonStyle(.glass)
    }.padding(20)
  }
}

private struct TranslucentBackdrop: NSViewRepresentable {
  func makeNSView(context: Context) -> NSVisualEffectView {
    let v = NSVisualEffectView()
    v.blendingMode = .behindWindow
    v.material = .hudWindow
    v.state = .active
    return v
  }
  func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct QuickSettings: View {
  @ObservedObject var shelf: Shelf
  let showMenu: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section {
          Toggle("在菜单栏显示", isOn: $shelf.showsMenuBar)
        } footer: {
          Text("隐藏图标不会停用快捷键。从启动台重新打开 OhMyClipboard 即可回到设置。")
        }
        Section {
          Toggle("显示截图浮窗", isOn: $shelf.showScreenshotThumbnail)
          Text("系统截图复制到剪贴板后，在右下角显示 5 秒。").font(.caption).foregroundStyle(.secondary)
        }
        Section("主题") {
          AppearancePicker(shelf: shelf)
          Picker("收藏夹布局", selection: $shelf.boardLayout) {
            ForEach(BoardLayout.allCases) { layout in Text(layout.label).tag(layout) }
          }.pickerStyle(.segmented)
          if shelf.theme == .glass { Toggle("清透玻璃", isOn: $shelf.clearGlass) }
        }
      }.formStyle(.grouped)
      HStack {
        Button("退出 OhMyClipboard") { shelf.onQuit?() }
        Spacer()
        if shelf.positionSaved { Button("恢复跟随鼠标") { shelf.onResetPosition?() } }
        Button("全部菜单…", action: showMenu)
      }.padding(.horizontal, 20).padding(.bottom, 18)
    }.frame(width: 448, height: 532).background(Color(nsColor: .windowBackgroundColor))
  }
}
