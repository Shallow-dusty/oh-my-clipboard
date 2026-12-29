import AppKit
import SwiftUI

@MainActor func verifyPanelControls(_ out: URL) throws {
  let suite = "org.ohmyclipboard.test." + UUID().uuidString
  let defaults = UserDefaults(suiteName: suite)!
  defer { defaults.removePersistentDomain(forName: suite) }
  let screen = NSRect(x: -1680, y: 120, width: 1660, height: 1020)
  let panel = NSPanel(
    contentRect: NSRect(x: -1490, y: 380, width: 458, height: 442),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  panel.isReleasedWhenClosed = false
  let grip = GripView(frame: NSRect(x: 179, y: 427, width: 100, height: 15))
  panel.contentView!.addSubview(grip)
  let before = panel.frame
  var moves = 0
  grip.end = { frame in
    moves += 1
    PanelLocation(frame: frame, bounds: screen, display: "dummy").save(to: defaults)
  }
  func event(_ kind: NSEvent.EventType, _ delta: NSPoint) -> NSEvent {
    let p = NSPoint(x: before.midX + delta.x, y: before.maxY - 7 + delta.y)
    return NSEvent.mouseEvent(
      with: kind, location: panel.convertPoint(fromScreen: p), modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
  }
  grip.mouseDown(with: event(.leftMouseDown, .zero))
  grip.mouseUp(with: event(.leftMouseUp, .zero))
  precondition(PanelLocation.read(from: defaults) == nil && moves == 0)
  let diff = NSPoint(x: 168, y: 83)
  grip.mouseDown(with: event(.leftMouseDown, .zero))
  grip.mouseDragged(with: event(.leftMouseDragged, NSPoint(x: 58, y: 15)))
  grip.mouseDragged(with: event(.leftMouseDragged, diff))
  grip.mouseUp(with: event(.leftMouseUp, diff))
  let saved = PanelLocation.read(from: UserDefaults(suiteName: suite)!)!
  let expected = before.offsetBy(dx: 168, dy: 83)
  precondition(
    moves == 1 && panel.frame == expected && saved.frame(size: before.size, in: screen) == expected)
  let smaller = NSRect(x: 0, y: 40, width: 940, height: 620)
  for theme in PasteTheme.allCases {
    for style in ClipStyle.allCases {
      let size = theme.size(style)
      let frame = saved.frame(size: size, in: screen)
      precondition(frame.maxY == expected.maxY && frame.minX == expected.minX)
      precondition(smaller.contains(saved.frame(size: size, in: smaller)))
    }
  }
  defaults.removeObject(forKey: PanelLocation.key)
  precondition(PanelLocation.read(from: defaults) == nil)
  print(
    "PASS panel drag, restore from defaults, click without drag, four theme sizes, external display fallback, reset"
  )

  let store = out.appendingPathComponent("test-store-" + UUID().uuidString, isDirectory: true)
  let file = store.appendingPathComponent("data.plist")
  defer {
    try? FileManager.default.removeItem(at: file)
    try? FileManager.default.removeItem(at: store)
  }
  let sh = Shelf(file)
  let regular = Clip(text: "01", origin: "Test")
  let pin = Clip(text: "02", origin: "Test", pinned: true)
  let favorite = Clip(
    text: "03", alias: "Bookmark", origin: "Test", dialSlot: 3, starred: true,
    folders: ["Code", "Read"])
  let both = Clip(text: "04", origin: "Test", starred: true, pinned: true)
  let fresh = Clip(text: "05", origin: "Test")
  precondition(sh.change { $0 = [regular, pin, favorite, both] })
  let fileBefore = try Data(contentsOf: file)
  sh.askClear(.history)
  precondition(sh.pendingClear?.ids == [regular.id])
  sh.cancelEdits()
  precondition(sh.items.count == 4 && sh.pendingClear == nil)
  sh.askClear(.history)
  sh.record(fresh)
  sh.confirmClear()
  let fileAfter = try Data(contentsOf: file)
  precondition(fileAfter == fileBefore && sh.items.count == 4 && sh.items.first?.id == fresh.id)
  precondition(sh.items.filter(\.starred).count == 2 && sh.groups.count == 2)
  sh.filter("Code")
  precondition(sh.clearKind == .favorites)
  sh.askClear(.favorites)
  precondition(sh.pendingClear?.ids.count == 2)
  sh.confirmClear()
  precondition(sh.groups.isEmpty && sh.items.count == 4 && sh.items.filter(\.pinned).count == 2)
  precondition(sh.items.allSatisfy { !$0.starred && $0.alias == nil && $0.dialSlot == nil })
  let reloaded = Shelf(file)
  precondition(reloaded.items.count == 2 && reloaded.items.allSatisfy { $0.pinned && !$0.starred })
  sh.askClear(.history)
  sh.pin(fresh.id)
  sh.confirmClear()
  precondition(sh.items.count == 3 && sh.items.allSatisfy(\.pinned))
  print(
    "PASS clear scope, cancel, intervening copy, favorite groups unchanged byte for byte, separate unstar, pins across restart"
  )
}
