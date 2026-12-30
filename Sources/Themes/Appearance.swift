import SwiftUI

extension Color {
  init(rgb value: Int) {
    self.init(
      .sRGB, red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
      blue: Double(value & 255) / 255)
  }
}

extension PasteTheme {
  var accent: Color {
    switch self {
    case .glass: .accentColor
    case .ticket: Color(rgb: 0x9F3926)
    case .darkroom: Color(rgb: 0xFFCA62)
    }
  }
  var accentInk: Color { self == .darkroom ? Color(rgb: 0x211805) : .white }
  var bookmark: Color {
    switch self {
    case .glass: .accentColor
    case .ticket: Color(rgb: 0x116155)
    case .darkroom: Color(rgb: 0x75D9D5)
    }
  }
  var pin: Color {
    switch self {
    case .glass: .orange
    case .ticket: Color(rgb: 0xAC4021)
    case .darkroom: accent
    }
  }
  var symbol: String {
    switch self {
    case .glass: "drop.halffull"
    case .ticket: "ticket"
    case .darkroom: "film"
    }
  }
  var secondaryDesign: Font.Design { self == .darkroom ? .monospaced : .default }
  var controlRadius: CGFloat {
    switch self {
    case .glass: 30
    case .ticket: 9
    case .darkroom: 7
    }
  }
}

struct PanelMaterial: View {
  let theme: PasteTheme
  let opaque: Bool
  var body: some View {
    ZStack {
      switch theme {
      case .glass: Color.clear
      case .ticket:
        LinearGradient(
          colors: [Color(rgb: 0xFBF5E9), Color(rgb: 0xF4EAD7)], startPoint: .top, endPoint: .bottom)
        if !opaque { PaperFibers() }
      case .darkroom:
        LinearGradient(
          colors: [Color(rgb: 0x242527), Color(rgb: 0x141517)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct MaterialRim: View {
  let theme: PasteTheme
  let highContrast: Bool
  var body: some View {
    let rim = RoundedRectangle(cornerRadius: 25, style: .continuous)
    let paper = theme == .ticket
    ZStack {
      rim.strokeBorder(
        highContrast ? Color.primary : paper ? Color(rgb: 0xBBA988) : Color(rgb: 0x5A5C60),
        lineWidth: highContrast ? 1.5 : 0.8)
      rim.inset(by: 1).strokeBorder(
        LinearGradient(
          colors: [Color.white.opacity(paper ? 0.85 : 0.16), .clear, .black.opacity(0.08)],
          startPoint: .top, endPoint: .bottom), lineWidth: 1)
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

// These decorations never change the control's size or the pointer target.
struct MaterialControl: View {
  let theme: PasteTheme
  let selected: Bool
  let prominent: Bool
  let pressed: Bool
  let strength: Double
  @Environment(\.colorSchemeContrast) private var contrast
  var body: some View {
    let paper = theme == .ticket
    let shape = RoundedRectangle(cornerRadius: theme.controlRadius, style: .continuous)
    let filled = selected && prominent
    let neutral = paper ? Color(rgb: 0xFFFCF4) : Color(rgb: 0x383A3E)
    ZStack {
      shape.fill(filled ? theme.accent : neutral)
      if selected && !prominent {
        shape.fill(theme.accent.opacity(paper ? 0.11 : 0.16))
      }
      if pressed { shape.fill(.black.opacity(0.1)) }
      shape.strokeBorder(
        contrast == .increased
          ? Color.primary
          : filled
            ? theme.accent : selected ? theme.accent.opacity(0.64) : Color.primary.opacity(0.16),
        lineWidth: 0.9)
      shape.inset(by: 1).strokeBorder(
        LinearGradient(
          colors: [Color.white.opacity(paper ? 0.48 : 0.18), .clear], startPoint: .top,
          endPoint: .bottom), lineWidth: 1)
    }
    .shadow(color: .black.opacity(pressed ? 0.04 : 0.16), radius: 1.5, y: pressed ? 0 : 1)
    .opacity(strength).allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct ViewfinderCorners: Shape {
  func path(in rect: CGRect) -> Path {
    let r = rect.insetBy(dx: 1.5, dy: 1.5)
    var p = Path()
    for x in [r.minX, r.maxX] {
      for y in [r.minY, r.maxY] {
        let dx: CGFloat = x == r.minX ? 1 : -1
        let dy: CGFloat = y == r.minY ? 1 : -1
        p.move(to: CGPoint(x: x + dx * 10, y: y))
        p.addLine(to: CGPoint(x: x + dx * 3, y: y))
        p.addQuadCurve(to: CGPoint(x: x, y: y + dy * 3), control: CGPoint(x: x, y: y))
        p.addLine(to: CGPoint(x: x, y: y + dy * 10))
      }
    }
    return p
  }
}

struct DarkroomTile: View {
  let selected: Bool
  let row: Bool
  @Environment(\.colorSchemeContrast) private var contrast
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
    let accent = PasteTheme.darkroom.accent
    ZStack {
      shape.fill(selected ? Color(rgb: 0x39332A) : row ? Color.clear : Color(rgb: 0x292A2E))
      if selected {
        shape.strokeBorder(accent.opacity(contrast == .increased ? 1 : 0.55), lineWidth: 0.8)
        ViewfinderCorners().stroke(accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
      } else if !row {
        shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
      } else {
        Divider().padding(.horizontal, 8).frame(maxHeight: .infinity, alignment: .bottom)
      }
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

// Simulate a strip of film along the upper and lower edges, outside the image frames.
struct FilmPerforations: View {
  var body: some View {
    Canvas { context, size in
      let n = max(1, Int(size.width / 16))
      let gap = size.width / CGFloat(n)
      var p = Path()
      for col in 0..<n {
        for y in [CGFloat(2.0), size.height - 5.5] {
          p.addRoundedRect(
            in: CGRect(x: (CGFloat(col) + 0.5) * gap - 3.5, y: y, width: 7, height: 3.5),
            cornerSize: CGSize(width: 1, height: 1))
        }
      }
      context.fill(p, with: .color(.white.opacity(0.19)))
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

// A schematic preview never reads the clipboard or depends on a particular screenshot.
struct AppearancePicker: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    HStack(spacing: 15) {
      ForEach(PasteTheme.allCases) { theme in
        let active = theme == shelf.theme
        Button {
          shelf.chooseTheme(theme)
        } label: {
          VStack(spacing: 7) {
            AppearanceSample(theme: theme)
              .frame(maxWidth: .infinity).frame(height: 68)
              .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
              .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(
                  .primary.opacity(0.13), lineWidth: 0.7)
              )
              .padding(3)
              .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(
                  active ? Color.accentColor : Color.clear, lineWidth: 2.5))
            Text(theme.rawValue).font(.system(size: 12, weight: active ? .semibold : .regular))
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
          .accessibilityLabel(theme.rawValue)
          .accessibilityAddTraits(active ? .isSelected : [])
      }
    }.padding(.vertical, 4)
  }
}
private struct AppearanceSample: View {
  let theme: PasteTheme
  var body: some View {
    let glass = theme == .glass
    let paper = theme == .ticket
    let accent = glass ? Color(rgb: 0x90C9FF) : theme.accent
    let ink = paper ? Color(rgb: 0x5C452E) : .white
    VStack(spacing: 4) {
      HStack(spacing: 6) {
        Capsule().fill(ink.opacity(0.16))
        RoundedRectangle(cornerRadius: 3).fill(ink.opacity(0.22)).frame(width: 26)
          .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3).fill(accent).frame(width: 10)
          }
      }.frame(height: 8)
      ForEach(0..<3, id: \.self) { i in
        HStack(spacing: 4) {
          RoundedRectangle(cornerRadius: 1.5).fill(ink.opacity(0.55)).frame(width: 7, height: 7)
          Capsule().fill(ink.opacity(0.48)).frame(width: i == 1 ? 23 : 34, height: 2.5)
          Spacer(minLength: 0)
          if paper { Rectangle().fill(ink.opacity(0.20)).frame(width: 1) }
          if i != 1 {
            Image(systemName: "bookmark.fill").font(.system(size: 5)).foregroundStyle(
              paper ? theme.bookmark : accent)
          }
        }.padding(.horizontal, 5).frame(height: 11)
          .background {
            let tile = RoundedRectangle(cornerRadius: glass ? 4 : 2)
            if paper {
              tile.fill([Nature.note.stock, Nature.picture.stock, Nature.link.stock][i])
            } else if i == 0 {
              tile.fill(accent.opacity(glass ? 0.32 : 0.17))
            }
            if i == 0 { tile.strokeBorder(accent, lineWidth: 0.9) }
          }
      }
    }.padding(.horizontal, 8).padding(.vertical, 7).background {
      if glass {
        LinearGradient(
          colors: [Color(rgb: 0x527B9B), Color(rgb: 0x323953)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      } else {
        PanelMaterial(theme: theme, opaque: true)
      }
    }.accessibilityHidden(true)
  }
}
