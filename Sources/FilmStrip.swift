import AppKit
import SwiftUI

enum FilmLayout {
  static let card = CGSize(width: 120, height: 86)
  static let gap: CGFloat = 16
  static let inset: CGFloat = 16
  static let count = 4
  static let stripHeight: CGFloat = 124
  static let hoverScale: CGFloat = 1.14
  static let panel = CGSize(
    width: 2 * inset + CGFloat(count) * card.width + CGFloat(count - 1) * gap, height: 250)

  // Size the image itself to fit, then reserve the surrounding title and padding.
  static func preview(image: CGSize, panel: NSRect, screen: NSRect) -> NSRect {
    let area = screen.insetBy(dx: 10, dy: 10)
    let padding = CGSize(width: 34, height: 80)
    let gap: CGFloat = 10
    let candidates = [
      NSRect(
        x: panel.maxX + gap, y: area.minY, width: max(0, area.maxX - panel.maxX - gap),
        height: area.height),
      NSRect(
        x: area.minX, y: area.minY, width: max(0, panel.minX - area.minX - gap), height: area.height
      ),
      NSRect(
        x: area.minX, y: panel.maxY + gap, width: area.width,
        height: max(0, area.maxY - panel.maxY - gap)),
      NSRect(
        x: area.minX, y: area.minY, width: area.width, height: max(0, panel.minY - area.minY - gap)),
    ]
    let ratio = max(1, image.width) / max(1, image.height)
    func fit(_ space: NSRect) -> CGSize {
      let w = max(0, min(space.width, 680) - padding.width)
      let h = max(0, min(space.height, 530) - padding.height)
      return CGSize(width: min(w, h * ratio), height: min(h, w / ratio))
    }
    let valid = candidates.indices.filter {
      candidates[$0].width >= 245 && candidates[$0].height >= 175
    }
    let side = valid.max { fit(candidates[$0]).width < fit(candidates[$1]).width }
    let zone = side.map { candidates[$0] } ?? area
    let fitted = fit(zone)
    let width = min(zone.width, max(245, ceil(fitted.width) + padding.width))
    let height = min(zone.height, max(175, ceil(fitted.height) + padding.height))
    var x = max(zone.minX, min(panel.midX - width / 2, zone.maxX - width))
    var y = max(zone.minY, min(panel.midY - height / 2, zone.maxY - height))
    switch side {
    case 0: x = zone.minX
    case 1: x = zone.maxX - width
    case 2: y = zone.minY
    case 3: y = zone.maxY - height
    default: break
    }
    return NSRect(x: x, y: y, width: width, height: height)
  }
}

struct FilmTile: View {
  let clip: Clip
  let selected: Bool
  let hovered: Bool
  @Environment(\.clipboardTheme) private var theme

  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.itemActionsVisible) private var actionsVisible
  private var captionWidth: CGFloat {
    if actionsVisible || clip.pinned { return 53 }
    return clip.starred ? 75 : FilmLayout.card.width
  }
  private var enlarged: Bool { hovered && selected && !reduced }
  private var snippet: String {
    let text = clip.text.prefix(160)
    if clip.isLink {
      return String(
        clip.trimmed.dropFirst(clip.trimmed.prefix(8).lowercased() == "https://" ? 8 : 7).prefix(
          160))
    }
    return String(text)
  }
  var body: some View {
    VStack(spacing: 6) {
      Group {
        if clip.image {
          ClipPicture(clip: clip, pixels: 288) { image in
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
              .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous)).padding(3)
          }
        } else if clip.colorSample != nil {
          ContentPreview(c: clip).padding(3)
        } else {
          Text(snippet)
            .font(.system(size: clip.code ? 11 : 12, design: clip.code ? .monospaced : .default))
            .foregroundStyle(clip.isLink ? theme.accent : .primary)
            .lineLimit(4).lineSpacing(2).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9).padding(
              .vertical, 5)
        }
      }
      .frame(width: FilmLayout.card.width, height: FilmLayout.card.height)
      .background { RecordTile(clip: clip, selected: selected, radius: 10, film: true) }
      .shadow(color: .black.opacity(enlarged ? 0.16 : 0), radius: 4, y: 2)
      .scaleEffect(enlarged ? FilmLayout.hoverScale : 1)
      .offset(y: enlarged ? -1 : 0)
      Text(clip.alias ?? clip.displayOrigin).lineLimit(1).help(clip.alias ?? clip.displayOrigin)
        .truncationMode(.tail)
        .font(
          .system(size: 11, weight: selected ? .semibold : .medium, design: theme.secondaryDesign)
        )
        .foregroundStyle(selected && theme != .glass ? theme.accent : Color.primary)
        .allowsTightening(true).minimumScaleFactor(0.88)
        .frame(width: captionWidth, height: 15, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .offset(y: enlarged ? 3 : 0)
    }
    .frame(width: FilmLayout.card.width, height: 107)
    .animation(reduced ? nil : .spring(response: 0.22, dampingFraction: 0.9), value: enlarged)
  }
}
