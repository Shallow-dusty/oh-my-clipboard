import AppKit
import SwiftUI

@MainActor enum OpticsChecks {
  static func run() -> Int {
    let app = NSApplication.shared
    let model = Shelf.sandbox()
    model.clearGlass = true
    let size = ClipStyle.list.size
    let root = OhMyClipboardRoot(shelf: model)
      .background(
        LinearGradient(
          colors: [
            Color(red: 0.13, green: 0.29, blue: 0.42),
            Color(red: 0.24, green: 0.24, blue: 0.39), Color(red: 0.1, green: 0.17, blue: 0.25),
          ],
          startPoint: .topLeading, endPoint: .bottomTrailing),
        in: RoundedRectangle(cornerRadius: 25))
    let host = NSHostingView(rootView: root)
    let win = NSPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
    win.isReleasedWhenClosed = false
    win.alphaValue = 0
    win.setFrameOrigin(NSPoint(x: -22000, y: -22000))
    win.contentView = host
    host.frame = NSRect(origin: .zero, size: size)
    win.orderBack(nil)
    defer {
      win.orderOut(nil)
      win.close()
    }
    var misses = 0
    var taken = 0
    model.onPaste = { _, _ in taken += 1 }
    func check(_ ok: Bool, _ name: String) {
      if !ok { misses += 1 }
      print(ok ? "PASS" : "CHECK", name)
    }
    func step(_ interval: Double) {
      let end = Date().addingTimeInterval(interval)
      while Date() < end {
        if let event = app.nextEvent(
          matching: .any, until: Date().addingTimeInterval(0.002), inMode: .default, dequeue: true),
          event.window === win
        {
          app.sendEvent(event)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.002))
      }
    }
    func mouse(_ kind: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
      let ev = NSEvent.mouseEvent(
        with: kind, location: NSPoint(x: x, y: size.height - y), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.windowNumber,
        context: nil, eventNumber: 61, clickCount: 1, pressure: kind == .leftMouseUp ? 0 : 1)!
      app.postEvent(ev, atStart: false)
      step(0.036)
    }
    func snapshot(_ label: String) {
      host.layoutSubtreeIfNeeded()
      guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try? bitmap.representation(using: .png, properties: [:])?.write(
        to: URL(fileURLWithPath: "private/glass-" + label + ".png"))
    }
    step(0.28)
    snapshot("rest")
    if !NSWorkspace.shared.isVoiceOverEnabled && !NSWorkspace.shared.isSwitchControlEnabled {
      // No mouse entered this offscreen panel. Hidden tools cannot intercept a click.
      let row = model.items[2]
      for x: CGFloat in [369, 396] {
        mouse(.leftMouseDown, x, 220)
        mouse(.leftMouseUp, x, 220)
      }
      check(
        !row.kept && model.items.first(where: { $0.id == row.id })?.kept == false && taken == 0,
        "idle row has no active hidden controls")
    }
    mouse(.leftMouseDown, 393, 120)
    mouse(.leftMouseUp, 393, 120)
    step(0.26)
    check(
      model.confirmUnstar == model.items.first?.id && taken == 0,
      "grouped bookmark asks before removal")
    model.cancelEdits()
    step(0.55)
    check(model.items.first?.starred == true && !model.confirming, "dismiss preserves bookmark")
    let first = size.width - 117
    mouse(.leftMouseDown, first, 34)
    mouse(.leftMouseDragged, first + 15, 33)
    mouse(.leftMouseDragged, first + 33, 30)
    snapshot("pull")
    check(model.style == .list && taken == 0, "drag keeps the view still until release")
    mouse(.leftMouseUp, first + 37, 34)
    step(0.26)
    check(model.style == .film, "segmented lens slides to film")
    mouse(.leftMouseDown, first + 40, 34)
    mouse(.leftMouseDragged, first + 80, 29)
    mouse(.leftMouseUp, first + 80, 66)
    check(model.style == .film, "release outside cancels")
    mouse(.leftMouseDown, first, 32)
    mouse(.leftMouseUp, first, 32)
    step(0.25)
    check(model.style == .list, "single click returns to list")
    let imageFilterX = size.width - (Interface.shared.language == .english ? 215 : 185)
    mouse(.leftMouseDown, imageFilterX, 77)
    mouse(.leftMouseUp, imageFilterX, 77)
    step(0.25)
    check(model.scope == "图片", "single-click image filter")
    snapshot("filter")
    mouse(.leftMouseDown, size.width - 48, 421)
    mouse(.leftMouseDragged, size.width - 32, 416)
    step(0.10)
    snapshot("press")
    mouse(.leftMouseUp, size.width - 32, 416)
    step(0.32)
    check(taken == 1, "elastic action calls the selection handler exactly once")
    mouse(.leftMouseDown, size.width - 48, 421)
    mouse(.leftMouseDragged, size.width - 48, 368)
    mouse(.leftMouseUp, size.width - 48, 365)
    step(0.2)
    check(taken == 1, "release outside the action never pastes")
    mouse(.leftMouseDown, size.width - 48, 421)
    mouse(.leftMouseUp, size.width - 48, 421)
    check(taken == 2, "plain click still delivers once")
    model.switchTo(.film)
    let film = NSRect(origin: .zero, size: FilmLayout.panel)
    win.setFrame(NSRect(origin: win.frame.origin, size: film.size), display: true)
    host.frame = film
    step(0.42)
    check(
      host.bounds.size == film.size && model.found.count == 4,
      "film shows all four sample photographs")
    snapshot("film")
    return misses
  }
}
