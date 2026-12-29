import AppKit
import SwiftUI

// The event target is a nonactivating, transparent test panel in this process.
// No general clipboard access, assistive permission, system key or foreground switch.
@main @MainActor enum CheckQuickPress {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    app.finishLaunching()
    let shelf = Shelf(
      FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("private.plist"))
    let sample = Clip(text: "Archive blue A4", origin: "Test")
    shelf.record(sample)
    shelf.record(Clip(text: "Contrast A5", origin: "Test"))
    var chosen: [UUID] = []
    shelf.onPaste = { c, _ in chosen.append(c.id) }
    var misses = 0
    for style in ClipStyle.allCases {
      chosen = []
      shelf.style = style
      let view = NSHostingView(rootView: OhMyClipboardRoot(shelf: shelf))
      let window = NSPanel(
        contentRect: NSRect(origin: .zero, size: style.size),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      window.alphaValue = 0
      window.ignoresMouseEvents = true
      window.isReleasedWhenClosed = false
      window.setFrameOrigin(NSPoint(x: -24000, y: -24000))
      window.contentView = view
      window.appearance = NSAppearance(named: .aqua)
      view.frame = NSRect(origin: .zero, size: style.size)
      window.orderBack(nil)
      defer {
        window.orderOut(nil)
        window.close()
      }
      window.displayIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
      view.layoutSubtreeIfNeeded()
      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: bitmap)
      let top = NSPoint(x: style.size.width / 2, y: style.size.height - 7)
      if !(view.hitTest(top) is GripView) {
        print("CHECK handle", style, String(describing: view.hitTest(top)))
        misses += 1
      } else {
        print("PASS drag handle hit", style)
      }
      let target: NSPoint
      switch style {
      case .list: target = NSPoint(x: 144, y: style.size.height - 170)
      case .film: target = NSPoint(x: 275, y: style.size.height - 175)
      case .board: target = NSPoint(x: 265, y: style.size.height - 151)
      }
      guard let hit = view.hitTest(target) else {
        print("No hit", style)
        misses += 1
        continue
      }
      let start = ProcessInfo.processInfo.systemUptime
      let events: [NSEvent] = [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { kind in
        NSEvent.mouseEvent(
          with: kind, location: target, modifierFlags: [],
          timestamp: start + (kind == .leftMouseDown ? 0 : 0.1), windowNumber: window.windowNumber,
          context: nil, eventNumber: 3, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!
      }
      print("In-process control", style, type(of: hit))
      window.ignoresMouseEvents = false
      for event in events { app.postEvent(event, atStart: false) }
      let end = Date().addingTimeInterval(0.45)
      while Date() < end {
        if let e = app.nextEvent(
          matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true),
          e.window === window
        {
          app.sendEvent(e)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      }
      if style == .list {
        let p = NSPoint(x: style.size.width - 42, y: style.size.height - 78)
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let click = NSEvent.mouseEvent(
            with: kind, location: p, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 4, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!
          app.postEvent(click, atStart: false)
        }
        let until = Date().addingTimeInterval(0.2)
        while Date() < until {
          if let event = app.nextEvent(
            matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default, dequeue: true),
            event.window === window
          {
            app.sendEvent(event)
          }
        }
        if shelf.pendingClear?.kind == .history && shelf.pendingClear?.ids.count == 2
          && shelf.items.count == 2
        {
          print("PASS visible clear button asks before removing")
        } else {
          print("CHECK clear confirmation")
          misses += 1
        }
        shelf.cancelEdits()
      }
      if chosen == [sample.id] {
        print("PASS", style, "one click delivered the second item")
      } else {
        print("CHECK", style, chosen.count)
        misses += 1
      }
    }
    // Sample every slot, not just a single point in the view.
    let wheel = Shelf(
      FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("test.plist"))
    for n in 1...9 { wheel.record(Clip(text: String(n), origin: "Synthetic")) }
    wheel.style = .board
    let size = ClipStyle.board.size
    let root = NSHostingView(rootView: PanelView(shelf: wheel))
    let host = NSPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    host.alphaValue = 0
    host.isReleasedWhenClosed = false
    host.setFrameOrigin(NSPoint(x: -24000, y: -24000))
    host.contentView = root
    host.orderBack(nil)
    defer {
      host.orderOut(nil)
      host.close()
    }
    root.frame = NSRect(origin: .zero, size: size)
    host.displayIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    root.layoutSubtreeIfNeeded()
    let direction = [0, 4, 7, 1, 2, 3, 6, 8, 5]
    for i in direction {
      var picked = [String]()
      wheel.onPaste = { c, _ in picked.append(c.text) }

      let point = NSPoint(x: Double(95 + i % 3 * 176), y: Double(470 - 145 - i / 3 * 106))
      for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let ev = NSEvent.mouseEvent(
          with: kind, location: point, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: host.windowNumber,
          context: nil, eventNumber: 5, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!
        app.postEvent(ev, atStart: false)
      }
      let end = Date().addingTimeInterval(0.26)
      while Date() < end {
        if let e = app.nextEvent(
          matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true),
          e.window === host
        {
          app.sendEvent(e)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      }
      if picked != [String(9 - i)] {
        print("Missed sector", i + 1, picked)
        misses += 1
      }
    }
    if misses > 0 { exit(2) }
    print("PASS all nine grid hit targets in random order")
  }
}
