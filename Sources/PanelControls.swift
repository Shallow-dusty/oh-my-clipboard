import AppKit
import SwiftUI

// Coordinates are offsets in points from the visible top left, not global desktop coordinates.
struct PanelLocation: Codable, Equatable {
  static let key = "PanelLocation.v1"
  let display: String
  let left: CGFloat
  let top: CGFloat

  init(frame: NSRect, bounds: NSRect, display: String) {
    self.display = display
    left = frame.minX - bounds.minX
    top = bounds.maxY - frame.maxY
  }

  static func read(from defaults: UserDefaults) -> Self? {
    guard let data = defaults.data(forKey: key),
      let value = try? JSONDecoder().decode(Self.self, from: data),
      value.left.isFinite, value.top.isFinite
    else { return nil }
    return value
  }

  func save(to defaults: UserDefaults) {
    if let bytes = try? JSONEncoder().encode(self) { defaults.set(bytes, forKey: Self.key) }
  }

  func frame(size: NSSize, in bounds: NSRect) -> NSRect {
    let w = min(size.width, bounds.width)
    let h = min(size.height, bounds.height)
    let x = max(bounds.minX, min(bounds.minX + left, bounds.maxX - w))
    let y = max(bounds.minY, min(bounds.maxY - top - h, bounds.maxY - h))
    return NSRect(x: x, y: y, width: w, height: h)
  }

  @MainActor static func identifier(_ screen: NSScreen) -> String {
    if let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
      let uuid = CGDisplayCreateUUIDFromDisplayID(n.uint32Value)?.takeRetainedValue()
    {
      return CFUUIDCreateString(nil, uuid) as String
    }
    return screen.localizedName
  }
  @MainActor static func screen(for frame: NSRect) -> NSScreen? {
    func area(_ screen: NSScreen) -> CGFloat {
      let overlap = frame.intersection(screen.frame)
      return overlap.isNull ? 0 : overlap.width * overlap.height
    }
    return NSScreen.screens.filter { area($0) > 0 }.max { area($0) < area($1) } ?? NSScreen.main
  }
}

struct PanelGrip: NSViewRepresentable {
  var lightInk: Bool
  let end: (NSRect) -> Void
  func makeNSView(context: Context) -> GripView { GripView(frame: .zero) }
  func updateNSView(_ v: GripView, context: Context) {
    v.toolTip = tr(.moveTip)
    v.setAccessibilityLabel(tr(.moveLabel))
    v.lightInk = lightInk
    v.end = end
  }
}

final class GripView: NSView {
  var lightInk = false { didSet { needsDisplay = true } }
  var end: ((NSRect) -> Void)?
  private var start: (NSPoint, NSRect)?
  private var moving = false
  private var hover = false
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override init(frame: NSRect) {
    super.init(frame: frame)
    setAccessibilityElement(true)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach { removeTrackingArea($0) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self,
        userInfo: nil))
  }
  override func mouseEntered(with event: NSEvent) {
    hover = true
    needsDisplay = true
  }
  override func mouseExited(with event: NSEvent) {
    hover = false
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    let w: CGFloat = hover || moving ? 44 : 36
    (lightInk ? NSColor.white : NSColor.labelColor).withAlphaComponent(
      hover || moving ? 0.66 : 0.34
    ).setFill()
    NSBezierPath(
      roundedRect: NSRect(x: bounds.midX - w / 2, y: bounds.midY - 2, width: w, height: 4),
      xRadius: 2, yRadius: 2
    ).fill()
  }
  override func mouseDown(with event: NSEvent) {
    guard let w = window else { return }
    start = (w.convertPoint(toScreen: event.locationInWindow), w.frame)
    moving = false
  }
  override func mouseDragged(with event: NSEvent) {
    guard let w = window, let (p, frame) = start else { return }
    let q = w.convertPoint(toScreen: event.locationInWindow)
    let dx = q.x - p.x
    let dy = q.y - p.y
    guard moving || hypot(dx, dy) >= 2 else { return }
    moving = true
    NSCursor.closedHand.set()
    w.setFrameOrigin(NSPoint(x: frame.minX + dx, y: frame.minY + dy))
  }
  override func mouseUp(with event: NSEvent) {
    start = nil
    if moving, let frame = window?.frame { end?(frame) }
    moving = false
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
  }
}

enum ClearKind: Equatable {
  case history, favorites
  case group(String)

  @MainActor var label: String {
    switch self {
    case .history: tr(.clearHistory)
    case .favorites: tr(.clearFavorites)
    case .group: tr(.clearGroup)
    }
  }
  @MainActor var help: String {
    switch self {
    case .history: tr(.clearHistoryTip)
    case .favorites: tr(.clearFavoritesTip)
    case .group: tr(.clearGroupTip)
    }
  }
  var symbol: String {
    switch self {
    case .history: "trash"
    case .favorites: "bookmark.slash"
    case .group: "folder.badge.minus"
    }
  }
}
struct ClearRequest {
  let kind: ClearKind
  let ids: Set<UUID>
  let through: UInt64
  @MainActor var title: String {
    switch kind {
    case .history: ids.count == 1 ? tr(.clearHistoryOne) : tr(.clearHistoryMany, ids.count)
    case .favorites: ids.count == 1 ? tr(.clearFavoritesOne) : tr(.clearFavoritesMany, ids.count)
    case .group(let name): tr(.clearGroupTitle, name)
    }
  }
  @MainActor var detail: String {
    switch kind {
    case .history: tr(.clearHistoryDetail)
    case .favorites: tr(.clearFavoritesDetail)
    case .group: ids.count == 1 ? tr(.clearGroupOne) : tr(.clearGroupMany, ids.count)
    }
  }
}

extension Shelf {
  var clearKind: ClearKind {
    if scope == "收藏" { return .favorites }
    // An unrecognized/stale scope must never authorize a global operation.
    return base.contains(scope) ? .history : .group(scope)
  }
  func eligible(_ item: Clip, for kind: ClearKind) -> Bool {
    switch kind {
    case .history: !item.kept
    case .favorites: item.starred
    case .group(let name): item.starred && item.folders.contains(name)
    }
  }
  func askClear(_ kind: ClearKind) {
    guard kind == clearKind, !confirming else { return }
    let ids = Set(items.filter { eligible($0, for: kind) }.map(\.id))
    guard !ids.isEmpty else { return }
    cancelEdits()
    pendingClear = ClearRequest(kind: kind, ids: ids, through: sequence)
  }
  func confirmClear() {
    guard let request = pendingClear else { return }
    guard request.kind == clearKind else {
      cancelEdits()
      return
    }
    switch request.kind {
    case .group(let name):
      guard groups.contains(name),
        change({ list in
          for i in list.indices where request.ids.contains(list[i].id) {
            list[i].folders.removeAll { $0 == name }
          }
        })
      else {
        pendingClear = nil
        return
      }
    case .history:
      // Ordinary items live in memory only. Never rewrite the retained file for this action.
      clearPendingArrivals(through: request.through)
      Thumbnails.shared.purge()
      items.removeAll { request.ids.contains($0.id) && !$0.kept }
      reconcileSelection()
    case .favorites:
      guard
        change({ list in
          for i in list.indices where request.ids.contains(list[i].id) && list[i].starred {
            list[i].starred = false
            list[i].alias = nil
            list[i].folders = []
            list[i].dialSlot = nil
          }
        })
      else {
        pendingClear = nil
        return
      }
      if !base.contains(historyScope) && !groups.contains(historyScope) { historyScope = "最近" }
    }
    cancelEdits()
  }
}

struct ClearButton: View {
  @ObservedObject var shelf: Shelf
  @State private var over = false
  var body: some View {
    let kind = shelf.clearKind
    let enabled = shelf.items.contains { shelf.eligible($0, for: kind) }
    Button {
      shelf.askClear(kind)
    } label: {
      HStack(spacing: 4) {
        Image(systemName: kind.symbol)
        Text(kind.label)
      }.font(.system(size: 12, weight: .medium)).fixedSize().padding(.horizontal, 6)
        .frame(height: 25)
        .foregroundStyle(over && enabled ? Color.red : Color.primary.opacity(0.78))
        .background(
          over && enabled ? Color.red.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 7)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { over = $0 }
      .opacity(enabled ? 1 : 0.48).disabled(!enabled || shelf.editing)
      .help(kind.help)
      .accessibilityLabel(kind.label)
  }
}

struct RemovalConfirmation: View {
  @ObservedObject var shelf: Shelf
  let title: String
  let detail: String
  let action: String
  var body: some View {
    ZStack {
      Color.black.opacity(0.17).contentShape(Rectangle()).onTapGesture {
        shelf.dismissInteraction()
      }
      VStack(alignment: .leading, spacing: 12) {
        Text(title).font(.headline)
        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true)
        HStack {
          Spacer()
          Button(tr(.cancel)) { shelf.dismissInteraction() }
            .overlay {
              if !shelf.confirmSelected {
                RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2)
                  .allowsHitTesting(false)
              }
            }
          Button(action, role: .destructive) { shelf.confirmAction() }
            .overlay {
              if shelf.confirmSelected {
                RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 2)
                  .allowsHitTesting(false)
              }
            }
            .buttonStyle(.borderedProminent).tint(.red)
        }.controlSize(.large)
      }.padding(20).frame(width: 322).background(
        .regularMaterial, in: RoundedRectangle(cornerRadius: 18)
      )
      .shadow(color: .black.opacity(0.2), radius: 18, y: 4)
    }.clipShape(RoundedRectangle(cornerRadius: 20))
  }
}
