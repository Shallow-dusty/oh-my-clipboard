import AppKit
import SwiftUI

@MainActor func verifyPanelControls(_ out: URL) throws {
  precondition(FilmLayout.panel == NSSize(width: 560, height: 250))
  precondition(ClipStyle.film.size == FilmLayout.panel)
  precondition(FilmLayout.card == CGSize(width: 120, height: 86))
  precondition(FilmLayout.card.width * (FilmLayout.hoverScale - 1) / 2 < FilmLayout.gap)
  for monitor in [
    NSRect(x: -1920, y: 80, width: 1920, height: 1000),
    NSRect(x: 0, y: 0, width: 1024, height: 730),
  ] {
    for anchor in [
      monitor.origin, NSPoint(x: monitor.midX - 280, y: monitor.midY - 125),
      NSPoint(x: monitor.maxX - 560, y: monitor.maxY - 250),
    ] {
      let strip = NSRect(origin: anchor, size: FilmLayout.panel)
      for image in [
        NSSize(width: 1600, height: 900), NSSize(width: 280, height: 1440),
        NSSize(width: 420, height: 420),
      ] {
        let preview = FilmLayout.preview(image: image, panel: strip, screen: monitor)
        precondition(monitor.contains(preview) && !strip.intersects(preview))
      }
    }
  }
  print("PASS film dimensions and preview placement on 18 screen/position/image combinations")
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
  for style in ClipStyle.allCases {
    let size = style.size
    let frame = saved.frame(size: size, in: screen)
    precondition(frame.maxY == expected.maxY && frame.minX == expected.minX)
    precondition(smaller.contains(saved.frame(size: size, in: smaller)))
  }
  defaults.removeObject(forKey: PanelLocation.key)
  precondition(PanelLocation.read(from: defaults) == nil)
  print(
    "PASS panel drag, restore from defaults, click without drag, three shared view sizes, external display fallback, reset"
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
  precondition(sh.createGroup("置顶", adding: favorite.id))
  sh.filter("置顶")
  precondition(sh.found.map(\.id) == [favorite.id])
  sh.filter(Shelf.pinnedScope)
  precondition(sh.found.map(\.id) == [pin.id, both.id])
  precondition(
    Shelf.scopeTitle(Shelf.pinnedScope) == tr(.pinned) && Shelf.scopeTitle("置顶") != tr(.pinned))
  precondition(sh.deleteGroup("置顶"))
  sh.filter("最近")
  print("PASS promoted records remain independent of a folder called 置顶")
  precondition(sh.writer.flush())
  let fileBefore = try Data(contentsOf: file)
  sh.requestFavorite(favorite.id)
  precondition(sh.confirming && sh.confirmUnstar == favorite.id)
  sh.cancelEdits()
  let afterCancel = try Data(contentsOf: file)
  precondition(!sh.confirming && afterCancel == fileBefore)
  print("PASS cancel keeps bookmark, title, groups and assigned slot")
  sh.askClear(.history)
  precondition(sh.pendingClear?.ids == [regular.id])
  sh.cancelEdits()
  precondition(sh.items.count == 4 && sh.pendingClear == nil)
  sh.askClear(.history)
  sh.record(fresh)
  sh.confirmClear()
  precondition(sh.writer.flush())
  let fileAfter = try Data(contentsOf: file)
  precondition(fileAfter == fileBefore && sh.items.count == 4 && sh.items.first?.id == fresh.id)
  precondition(sh.items.filter(\.starred).count == 2 && sh.groups.count == 2)
  sh.filter("Code")
  precondition(sh.clearKind == .group("Code"))
  sh.askClear(.favorites)
  precondition(sh.pendingClear == nil)
  sh.askClear(sh.clearKind)
  precondition(sh.pendingClear?.ids == [favorite.id])
  sh.confirmClear()
  precondition(sh.scope == "Code" && sh.groups.count == 2 && sh.found.isEmpty)
  precondition(sh.items.first { $0.id == favorite.id }?.folders == ["Read"])
  precondition(sh.items.filter(\.starred).count == 2)
  sh.filter("收藏")
  precondition(sh.clearKind == .favorites)
  sh.askClear(.favorites)
  precondition(sh.pendingClear?.ids.count == 2)
  sh.confirmClear()
  precondition(
    sh.groups == ["Code", "Read"] && sh.items.count == 4 && sh.items.filter(\.pinned).count == 2)
  precondition(sh.items.allSatisfy { !$0.starred && $0.alias == nil && $0.dialSlot == nil })
  precondition(sh.writer.flush())
  let reloaded = Shelf(file)
  precondition(reloaded.items.count == 2 && reloaded.items.allSatisfy { $0.pinned && !$0.starred })
  sh.filter("最近")
  sh.askClear(.history)
  sh.pin(fresh.id)
  sh.confirmClear()
  precondition(sh.writer.flush())
  precondition(sh.items.count == 3 && sh.items.allSatisfy(\.pinned))
  print(
    "PASS clear scope, cancel, intervening copy, favorite groups unchanged byte for byte, separate unstar, pins across restart"
  )
}
