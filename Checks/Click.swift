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
    shelf.sample = true
    let sample = Clip(text: "Archive blue A4", origin: "Test")
    shelf.record(sample)
    shelf.record(Clip(text: "Contrast A5", origin: "Test"))
    var chosen: [UUID] = []
    shelf.onPaste = { c, _ in chosen.append(c.id) }
    var misses = OpticsChecks.run()
    for theme in PasteTheme.allCases {
      shelf.chooseTheme(theme)
      for style in ClipStyle.allCases {
        chosen = []
        shelf.style = style
        // These panels live offscreen. Show the same controls as a hovered row for hit testing.
        let view = NSHostingView(
          rootView: OhMyClipboardRoot(shelf: shelf).environment(\.itemActionsVisible, true))
        let window = NSPanel(
          contentRect: NSRect(origin: .zero, size: style.size),
          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(NSPoint(x: -24000, y: -24000))
        window.contentView = view
        window.appearance = NSAppearance(named: theme == .ticket ? .darkAqua : .aqua)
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
        case .film: target = NSPoint(x: 212, y: style.size.height - 140)
        case .board: target = NSPoint(x: 265, y: style.size.height - 151)
        }
        guard let hit = view.hitTest(target) else {
          print("No hit", style)
          misses += 1
          continue
        }
        print("In-process control", theme, style, type(of: hit))
        window.ignoresMouseEvents = false
        func click(_ p: NSPoint) {
          for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let click = NSEvent.mouseEvent(
              with: kind, location: p, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
              context: nil, eventNumber: 4, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!
            app.postEvent(click, atStart: false)
          }
          let until = Date().addingTimeInterval(0.25)
          while Date() < until {
            if let event = app.nextEvent(
              matching: .any, until: Date().addingTimeInterval(0.01), inMode: .default,
              dequeue: true),
              event.window === window
            {
              app.sendEvent(event)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
          }
        }
        let pinX: CGFloat
        let bookmarkX: CGFloat
        let y: CGFloat
        switch style {
        case .list: (pinX, bookmarkX, y) = (369, 396, 120)
        case .film: (pinX, bookmarkX, y) = (81, 103, 196)
        case .board: (pinX, bookmarkX, y) = (119, 141, 175)
        }
        let first = shelf.found[0].id
        for (x, key) in [(pinX, \Clip.pinned), (bookmarkX, \Clip.starred)] {
          for expected in [true, false] {
            click(NSPoint(x: x, y: style.size.height - y))
            if shelf.items.first(where: { $0.id == first })?[keyPath: key] != expected
              || !chosen.isEmpty
            {
              print("CHECK action", style, x, expected, chosen.count)
              misses += 1
            } else {
              print("PASS", style, x, expected, "independent action without paste")
            }
          }
        }
        click(target)
        if style == .list {
          click(NSPoint(x: style.size.width - 42, y: style.size.height - 78))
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
    for theme in PasteTheme.allCases {
      wheel.chooseTheme(theme)
      for layout in BoardLayout.allCases {
        wheel.boardLayout = layout
        RunLoop.main.run(until: Date().addingTimeInterval(0.18))
        for i in direction {
          var picked = [String]()
          wheel.onPaste = { c, _ in picked.append(c.text) }

          let angle = Double(40 * i - 90) * Double.pi / 180
          let point =
            layout == .grid
            ? NSPoint(x: Double(95 + i % 3 * 176), y: Double(470 - 145 - i / 3 * 106))
            : NSPoint(x: 166 + 115 * cos(angle), y: 202 - 115 * sin(angle))
          for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let ev = NSEvent.mouseEvent(
              with: kind, location: point, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: host.windowNumber,
              context: nil, eventNumber: 5, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!
            app.postEvent(ev, atStart: false)
          }
          let end = Date().addingTimeInterval(0.14)
          while Date() < end {
            if let e = app.nextEvent(
              matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default,
              dequeue: true),
              e.window === host
            {
              app.sendEvent(e)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
          }
          if picked != [String(9 - i)] {
            print("Missed sector", theme, layout, i + 1, picked)
            misses += 1
          }
        }
        if misses == 0 { print("PASS", theme, layout, "nine direct targets") }
      }
    }
    if misses > 0 { exit(2) }
    print("PASS all nine grid hit targets in random order")
  }
}
