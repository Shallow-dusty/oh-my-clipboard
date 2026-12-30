import AppKit
import SwiftUI

private final class GroupTestPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

// The event target is a nonactivating, transparent test panel in this process.
// No general clipboard access, assistive permission, system key or foreground switch.
@main @MainActor enum CheckQuickPress {
  static func main() {
    if let language = CommandLine.arguments.dropFirst().first.flatMap(AppLanguage.init(rawValue:)) {
      Interface.shared.choice = language
    }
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
    func deliverClick(_ p: NSPoint, to window: NSWindow, settle: TimeInterval) {
      for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let click = NSEvent.mouseEvent(
          with: kind, location: p, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
          context: nil, eventNumber: 4, clickCount: 1, pressure: kind == .leftMouseDown ? 1 : 0)!
        app.postEvent(click, atStart: false)
      }
      // Drain the actual down/up pair before waiting for the UI to settle.
      // Pending AppKit events from a previous panel can otherwise consume
      // most of a fixed delay before this click reaches the new window.
      let deadline = Date().addingTimeInterval(1.5)
      var delivered = false
      while !delivered && Date() < deadline {
        if let event = app.nextEvent(
          matching: [.leftMouseDown, .leftMouseUp], until: Date().addingTimeInterval(0.02),
          inMode: .default, dequeue: true), event.window === window
        {
          app.sendEvent(event)
          delivered = event.type == .leftMouseUp
        }
      }
      if !delivered {
        print("CHECK undelivered mouse up", p)
        misses += 1
      }
      RunLoop.main.run(until: Date().addingTimeInterval(settle))
    }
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
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(NSPoint(x: -24000, y: -24000))
        window.contentView = view
        window.appearance = NSAppearance(named: theme == .ticket ? .darkAqua : .aqua)
        view.frame = NSRect(origin: .zero, size: style.size)
        window.orderBack(nil)
        defer {
          window.orderOut(nil)
          window.contentView = nil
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
        func click(_ p: NSPoint) { deliverClick(p, to: window, settle: 0.22) }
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
    // Exercise the real group controls without activating a window or typing into the user's app.
    let library = Shelf(
      FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("test.plist"), deferRead: true)
    library.sample = true
    let saved = Clip(
      text: "Saved", alias: "QA", origin: "Test", dialSlot: 3, starred: true, pinned: true)
    library.items = [saved]
    library.switchTo(.board)
    var accidentalPastes = 0
    library.onPaste = { _, _ in accidentalPastes += 1 }
    let groupHost = NSHostingView(rootView: OhMyClipboardRoot(shelf: library))
    let box = NSRect(origin: .zero, size: ClipStyle.board.size)
    let groupWindow = GroupTestPanel(
      contentRect: box, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    groupWindow.alphaValue = 0
    groupWindow.isReleasedWhenClosed = false
    groupWindow.setFrameOrigin(NSPoint(x: -23000, y: -23000))
    groupWindow.contentView = groupHost
    groupHost.frame = box
    groupWindow.orderBack(nil)
    groupWindow.displayIfNeeded()
    defer {
      groupWindow.orderOut(nil)
      groupWindow.close()
    }
    func tap(_ x: CGFloat, _ y: CGFloat) {
      deliverClick(NSPoint(x: x, y: box.height - y), to: groupWindow, settle: 0.25)
    }
    func checkControl(_ value: Bool, _ name: String) {
      if !value {
        print("CHECK group", name)
        misses += 1
      } else {
        print("PASS group", name)
      }
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    tap(Interface.shared.language == .english ? 170 : 143, 78)
    checkControl(library.managingGroups, "entry from favorites without any existing groups")
    tap(414, 32)
    checkControl(library.groupEdit == .create, "new group button")
    library.folder = "QA"
    RunLoop.main.run(until: Date().addingTimeInterval(0.16))
    tap(504, 79)
    checkControl(library.groups == ["QA"] && library.groupEdit == nil, "save an empty group")
    tap(480, 85)
    checkControl(
      library.groupEdit == .rename("QA") && library.folder == "QA", "edit loads current name")
    library.folder = "Travel"
    RunLoop.main.run(until: Date().addingTimeInterval(0.16))
    tap(504, 79)
    checkControl(library.groups == ["Travel"], "rename and save")
    library.setMembership(saved.id, in: "Travel", included: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    tap(85, 85)
    checkControl(
      !library.managingGroups && library.scope == "Travel" && library.found.count == 1,
      "row opens group filter")
    tap(500, 78)
    checkControl(library.pendingClear?.kind == .group("Travel"), "clear opens scoped confirmation")
    library.confirmAction()
    RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    checkControl(
      library.groups == ["Travel"] && library.items.first?.starred == true && library.found.isEmpty,
      "clear leaves empty group")
    tap(500, 78)
    checkControl(library.pendingClear == nil, "empty group cannot clear all favorites")
    library.setMembership(saved.id, in: "Travel", included: true)
    RunLoop.main.run(until: Date().addingTimeInterval(0.12))
    tap(122, 78)
    checkControl(library.managingGroups, "manager reopens in filtered view")
    tap(513, 85)
    checkControl(library.pendingGroupDeletion == "Travel", "trash asks before deleting")
    library.confirmAction()
    checkControl(
      library.groups.isEmpty && library.items.count == 1 && library.items.first?.dialSlot == 3
        && library.items.first?.alias == "QA" && library.items.first?.pinned == true
        && library.items.first?.starred == true,
      "deleting a nonempty group retains favorite and metadata")
    checkControl(accidentalPastes == 0 && !groupWindow.canBecomeKey, "no paste or keyboard focus")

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
          deliverClick(point, to: host, settle: 0.14)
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
