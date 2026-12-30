import AppKit
import Foundation

@MainActor func verifyGroups(_ out: URL) throws {
  let dir = out.appendingPathComponent("qa-groups-\(UUID())", isDirectory: true)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  let original = Clip(
    text: "hello", alias: "Pinned note", origin: "QA", dialSlot: 5, starred: true, pinned: true,
    folders: ["Read", "Work"])
  let other = Clip(text: "second", origin: "QA", starred: true, folders: ["Work"])
  let outside = Clip(
    text: "third", alias: "Only Read", origin: "QA", dialSlot: 2, starred: true, folders: ["Read"])
  let previous = [original, other, outside]
  let file = dir.appendingPathComponent("favorites.plist")
  for type in [PropertyListSerialization.PropertyListFormat.xml, .binary] {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = type
    let data = try encoder.encode(previous)
    try data.write(to: file)
    let old = Shelf(file)
    precondition(!old.failed && old.groups == ["Read", "Work"])
    let untouched = try Data(contentsOf: file)
    precondition(untouched == data && old.items.map(\.id) == previous.map(\.id))
  }
  let model = Shelf(file)
  defer { model.writer.flush() }
  let ordinary = Clip(text: "ordinary", origin: "QA")
  model.record(ordinary)
  precondition(model.createGroup("  New  "))
  precondition(!model.createGroup("new") && !model.createGroup(" \n") && !model.createGroup("收藏"))
  precondition(!model.createGroup("a\nb") && !model.createGroup(String(repeating: "a", count: 33)))
  precondition(!model.renameGroup("Work", to: "Read"))
  precondition(!model.createGroup("Work", adding: original.id))
  precondition(model.writer.flush())
  let migrated = Shelf(file)
  precondition(!migrated.failed && migrated.groups == ["New", "Read", "Work"])
  precondition(migrated.items.map(\.id) == previous.map(\.id))
  precondition(migrated.items[0].folders == original.folders)
  let emptyFile = dir.appendingPathComponent("empty.plist")
  let empty = Shelf(emptyFile)
  precondition(empty.createGroup("Only") && empty.renameGroup("Only", to: "Empty"))
  precondition(empty.writer.flush())
  let justGroups = Shelf(emptyFile)
  precondition(justGroups.items.isEmpty && justGroups.groups == ["Empty"])
  precondition(justGroups.deleteGroup("Empty") && justGroups.writer.flush())
  precondition(Shelf(emptyFile).groups.isEmpty)
  print(
    "PASS legacy XML and binary migrations, empty group persistence, duplicate and invalid names")

  model.filter("Work")
  model.switchTo(.board)
  model.boardLayout = .wheel
  model.selected = original.id
  precondition(model.renameGroup("Work", to: "项目"))
  precondition(model.scope == "项目" && model.historyScope == "项目" && model.selected == original.id)
  precondition(model.items.map(\.id) == [ordinary.id] + previous.map(\.id))
  precondition(model.found.map(\.id) == [original.id, other.id])
  precondition(model.dial[4]?.id == original.id)
  precondition(model.items[1].folders == ["Read", "项目"] && model.items[2].folders == ["项目"])
  model.switchTo(.list)
  precondition(model.scope == "项目" && model.groupCounts()["项目"] == 2)
  model.query = "hello"
  precondition(model.found.count == 1 && model.clearKind == .group("项目"))
  model.askClear(.favorites)
  precondition(model.pendingClear == nil)
  model.askClear(.history)
  precondition(model.pendingClear == nil)
  model.askClear(model.clearKind)
  precondition(model.pendingClear?.ids == [original.id, other.id])
  precondition(model.pendingClear!.title.contains("项目"))
  model.dismissInteraction()
  precondition(model.groupCounts()["项目"] == 2)
  model.askClear(model.clearKind)
  model.filter("Read")
  model.confirmClear()
  precondition(model.groupCounts()["项目"] == 2 && model.groupCounts()["Read"] == 2)
  model.filter("项目")
  model.askClear(model.clearKind)
  precondition(model.setMembership(outside.id, in: "项目", included: true))
  model.confirmAction()
  model.query = ""
  precondition(model.found.map(\.id) == [outside.id])
  precondition(model.items[1].folders == ["Read"] && model.items[2].folders.isEmpty)
  precondition(
    model.items[1].id == original.id && model.items[1].alias == original.alias
      && model.items[1].dialSlot == 5 && model.items[1].pinned)
  precondition(model.items.filter(\.starred).count == 3 && model.items.first?.id == ordinary.id)
  model.askClear(model.clearKind)
  model.confirmAction()
  precondition(model.scope == "项目" && model.found.isEmpty && model.groups.contains("项目"))
  model.askClear(model.clearKind)
  precondition(model.pendingClear == nil)
  precondition(model.writer.flush())
  let restored = Shelf(file)
  precondition(
    restored.groups == model.groups && restored.items.count == 3
      && restored.items.allSatisfy(\.starred))
  precondition(
    restored.items[0].alias == original.alias && restored.items[0].pinned
      && restored.items[0].dialSlot == 5)
  precondition(restored.items[0].folders == ["Read"] && restored.items[2].folders == ["Read"])
  print(
    "PASS rename tracks the active and previous scope; group clear keeps all favorites and untouched groups"
  )
  print(
    "PASS filtered clear snapshot, cancel, wrong scope rejected, late member safe, empty group disabled"
  )

  model.filter("Read")
  model.switchTo(.board)
  model.openGroups()
  model.askDeleteGroup("Read")
  model.dismissInteraction()
  precondition(
    model.managingGroups && model.pendingGroupDeletion == nil && model.groups.contains("Read"))
  model.askDeleteGroup("Read")
  model.confirmAction()
  precondition(
    model.managingGroups && !model.groups.contains("Read") && model.scope == "收藏"
      && model.historyScope == "最近")
  precondition(
    model.items.filter(\.starred).count == 3 && model.dial[4]?.id == original.id
      && model.dial[1]?.id == outside.id)
  precondition(model.items[1].alias == original.alias && model.items[1].pinned)
  precondition(
    model.items[3].alias == outside.alias && model.items.allSatisfy { $0.folders.isEmpty })
  model.cancelEdits()
  precondition(model.createGroup("Keep", adding: ordinary.id))
  precondition(model.setMembership(ordinary.id, in: "New", included: true))
  precondition(model.setMembership(ordinary.id, in: "Keep", included: false))
  precondition(
    model.items.first?.folders == ["New"] && model.items.first?.starred == true
      && model.groups.contains("Keep"))
  precondition(model.deleteGroup("New") && model.writer.flush())
  let reload = Shelf(file)
  precondition(reload.items.count == 4 && reload.items.allSatisfy(\.starred))
  precondition(reload.groups == model.groups && reload.items.allSatisfy { $0.folders.isEmpty })
  model.askClear(.favorites)
  model.confirmClear()
  precondition(!model.items.contains(where: \.starred) && model.items.filter(\.pinned).count == 1)
  precondition(model.writer.flush() && Shelf(file).groups == reload.groups)
  print(
    "PASS group deletion keeps membership elsewhere, pins, aliases and shortcuts across restart")
  print(
    "PASS explicit Clear Favorites removes favorites only at All Favorites and keeps the group catalog"
  )

  let overlap = Shelf(dir.appendingPathComponent("membership.plist"))
  precondition(overlap.change { $0 = [original, other, outside] })
  precondition(overlap.deleteGroup("Work"))
  precondition(overlap.items[0].folders == ["Read"] && overlap.items[1].folders.isEmpty)
  precondition(overlap.items[0].alias == original.alias && overlap.items.allSatisfy(\.starred))
  precondition(overlap.writer.flush())
  let reopened = Shelf(overlap.file)
  precondition(reopened.items[0].folders == ["Read"] && reopened.groups == ["Read"])
  precondition(reopened.items[0].pinned && reopened.items[0].dialSlot == 5)
  print("PASS deleting one overlapping group preserves the second across reload")

  let badFile = dir.appendingPathComponent("future.plist")
  let future = try PropertyListSerialization.data(
    fromPropertyList: ["version": 99, "groups": ["Later"], "clips": []], format: .binary, options: 0
  )
  try future.write(to: badFile)
  let damaged = Shelf(badFile)
  precondition(damaged.failed && !damaged.createGroup("replacement"))
  let preserved = try Data(contentsOf: badFile)
  precondition(preserved == future)
  let invalid = try PropertyListSerialization.data(
    fromPropertyList: ["version": 1, "groups": ["收藏"], "clips": []], format: .binary, options: 0)
  try invalid.write(to: badFile)
  precondition(Shelf(badFile).failed)
  print("PASS unsupported favorites version and reserved-name corruption stay read-only")
}
