import AppKit
import Carbon.HIToolbox
import SwiftUI

enum ClipStyle: Int, CaseIterable, Identifiable {
  case list, film, board
  var id: Int { rawValue }
  @MainActor var label: String { tr([CopyKey.list, .film, .favorites][rawValue]) }
  var symbol: String { ["list.bullet", "rectangle.stack", "bookmark"][rawValue] }
  var size: NSSize {
    switch self {
    case .list: return NSSize(width: 458, height: 442)
    case .film: return FilmLayout.panel
    case .board: return NSSize(width: 546, height: 456)
    }
  }
}

enum Nature {
  case picture, link, command
  case color(Int)
  case note, document
  var glyph: String {
    switch self {
    case .picture: return "photo.on.rectangle.angled"
    case .link: return "link"
    case .command: return "chevron.left.forwardslash.chevron.right"
    case .color: return "eyedropper"
    case .note: return "textformat"
    case .document: return "doc.plaintext"
    }
  }
}

struct Clip: Codable, Identifiable, Sendable {
  var id = UUID()
  var bundleID: String? = nil
  var text: String = ""
  var png: Data? = nil
  var alias: String? = nil
  var origin: String
  var when = Date()
  var dialSlot: Int? = nil
  var starred = false
  var pinned = false
  var folders: [String] = []
  var image: Bool { png != nil }
  var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
  var isLink: Bool {
    if case .link = nature { return true }
    return false
  }
  var code: Bool {
    if case .command = nature { return true }
    return false
  }
  var colorSample: NSColor? {
    guard case .color(let value) = nature else { return nil }
    return NSColor(
      srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
      blue: CGFloat(value & 255) / 255, alpha: 1)
  }
  @MainActor var formattedSize: String {
    Int64(size).formatted(
      .byteCount(style: .file, allowedUnits: .all, spellsOutZero: false).locale(
        Interface.shared.locale))
  }
  var kept: Bool { starred || pinned }
  var size: Int { png?.count ?? text.utf8.count }
  @MainActor var displayOrigin: String {
    if origin == "截屏" && image { return tr(.screenshot) }
    if origin == "截屏标注" && image { return tr(.markupSource) }
    return origin
  }
  @MainActor var title: String {
    if let alias, !alias.isEmpty { return alias }
    return image
      ? tr(.image) + " · " + formattedSize
      : String(text.prefix(160)).components(separatedBy: .newlines).joined(separator: " ")
  }
  func matches(_ other: Clip) -> Bool { text == other.text && png == other.png }
  #if SELF_TEST
    @MainActor static func read(_ pb: NSPasteboard, from origin: String, bundle: String) -> Clip? {
      input(pb, from: origin, bundle: bundle)?.resolve()
    }
  #endif
  func put(_ pb: NSPasteboard) -> Bool {
    pb.clearContents()
    if let png { return pb.setData(png, forType: .png) }
    return pb.setString(text, forType: .string)
  }
}

extension Clip {
  var nature: Nature {
    if image { return .picture }
    let trimmed = self.trimmed
    if trimmed.hasPrefix("#"), [4, 7].contains(trimmed.count),
      trimmed.dropFirst().allSatisfy({ $0.isHexDigit })
    {
      let body =
        trimmed.count == 4
        ? trimmed.dropFirst().map { String(repeating: String($0), count: 2) }.joined()
        : String(trimmed.dropFirst())
      if let value = Int(body, radix: 16) { return .color(value) }
    }
    let prefix = trimmed.prefix(8).lowercased()
    if prefix.hasPrefix("https://") || prefix.hasPrefix("http://") { return .link }
    if ["Ghostty", "终端", "iTerm2", "Terminal", "Xcode", "Cursor", "Visual Studio Code", "VS Code"]
      .contains(origin)
      || [
        "git ", "ls ", "pnpm ", "cargo ", "swift ", "npm ", "python ", "$ ", "docker ", "brew ",
        "cd ", "function ", "let ", "var ", "func ",
      ].contains(where: { trimmed.hasPrefix($0) })
    {
      return .command
    }
    return text.contains("\n") ? .document : .note
  }
}

@MainActor final class Shelf: ObservableObject {
  @Published var theme: PasteTheme = .glass
  @Published var boardLayout: BoardLayout = .grid
  @Published var directTarget = false
  var targetBundle = ""
  var piImageTarget = false
  func canPaste(_ item: Clip) -> Bool {
    directTarget
      && Shelf.pasteKey(
        target: targetBundle, image: item.image,
        multiline: item.text.contains(where: { $0.isNewline }), terminalImage: piImageTarget) != nil
  }
  @Published var confirmUnstar: UUID?
  func pin(_ id: UUID) { edit(id) { $0.pinned.toggle() } }
  func chooseTheme(_ new: PasteTheme) {
    // An appearance change must never change the selection, query, slot order or editing state.
    if theme != new { theme = new }
  }
  @Published var showsMenuBar = true
  @Published var showScreenshotThumbnail = true
  var onSettings: (() -> Void)?
  @Published var sample = false
  @Published var welcome = false
  @Published var clearGlass = false
  @Published var prompt: UUID?
  @Published var confirmSelected = false
  func removeRequest(_ id: UUID) {
    cancelEdits()
    prompt = id
  }
  func confirmAction() {
    confirmSelected = false
    if let name = pendingGroupDeletion {
      pendingGroupDeletion = nil
      deleteGroup(name)
      return
    }
    if pendingClear != nil {
      confirmClear()
      return
    }
    if let id = confirmUnstar {
      confirmUnstar = nil
      if items.contains(where: { $0.id == id && $0.starred }) { star(id) }
    } else if let id = prompt {
      prompt = nil
      change { $0.removeAll { $0.id == id } }
    }
  }
  @Published var pendingClear: ClearRequest?
  @Published var positionSaved = false
  var onResetPosition: (() -> Void)?
  var onMovePanel: ((NSRect) -> Void)?
  @Published var notice = ""
  var onAccept: ((Bool) -> Void)?
  var onQuit: (() -> Void)?
  var onLive: (() -> Void)?
  var onReveal: ((Clip?) -> Void)?
  var editing: Bool {
    managingGroups || naming != nil || addTo != nil || prompt != nil || confirming
  }
  func cancelEdits() {
    confirmSelected = false
    managingGroups = false
    groupEdit = nil
    pendingGroupDeletion = nil
    folder = ""
    confirmUnstar = nil
    naming = nil
    addTo = nil
    prompt = nil
    pendingClear = nil
    preview = nil
    if !failed && !unsaved { message = "" }
  }
  var historyScope = "最近"
  func switchTo(_ new: ClipStyle) {
    guard new != style else { return }
    if !board { historyScope = scope }
    let old = selected
    let previous = style
    style = new
    if new == .board && !groups.contains(scope) { scope = "收藏" }
    if previous == .board && new != .board {
      scope = (base + groups).contains(historyScope) ? historyScope : "最近"
    }
    selected =
      found.contains(where: { $0.id == old })
      ? old : (board ? dial.compactMap { $0 }.first?.id : found.first?.id)
    preview = nil
  }
  @Published var items: [Clip] = []
  @Published var showID = 0
  @Published var query = ""
  @Published var scope = "最近"
  @Published var selected: UUID?
  @Published var style: ClipStyle = .list
  var reel: Bool { style == .film }
  var board: Bool { style == .board }
  @Published var naming: UUID?
  @Published var nickname = ""
  func name(_ id: UUID) {
    let value = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty || items.contains(where: { $0.id == id && $0.starred }) else { return }
    guard value.count <= 42 else {
      message = tr(.longName)
      return
    }
    edit(id) { c in
      c.alias = value.isEmpty ? nil : value
      if !value.isEmpty { c.starred = true }
    }
    if message.isEmpty {
      naming = nil
      nickname = ""
    }
  }
  func pick(_ index: Int, copy: Bool = false) {
    if board {
      let source = dial
      let i = page(in: source) * 9 + index
      guard (0..<9).contains(index), source.indices.contains(i), let entry = source[i] else {
        return
      }
      selected = entry.id
      onPaste?(entry, copy)
      return
    }
    let rows = found
    guard rows.indices.contains(index) else { return }
    selected = rows[index].id
    onPaste?(rows[index], copy)
  }
  @Published var paused = true
  @Published var message = ""
  @Published var folder = ""
  @Published var addTo: UUID?
  @Published var managingGroups = false
  @Published var groupEdit: GroupEdit?
  @Published var pendingGroupDeletion: String?
  @Published var preview: UUID?
  var onLanguageChange: ((AppLanguage) -> Void)?
  var onPaste: ((Clip, Bool) -> Void)?
  var onToggle: (() -> Void)?
  let file: URL
  var failed = false
  // The old reserved key keeps existing user folders called “置顶” addressable.
  nonisolated static let pinnedScope = "固定"
  nonisolated static let builtInScopes = ["最近", "图片", "链接", pinnedScope, "收藏"]
  static func scopeTitle(_ key: String) -> String {
    switch key {
    case pinnedScope: return tr(.pinned)
    case "最近": return tr(.allHistory)
    case "图片": return tr(.images)
    case "链接": return tr(.links)
    case "收藏": return tr(.favorites)
    default:
      let reserved = [
        "置顶", tr(.pinned), tr(.allHistory), tr(.allFavorites), tr(.images), tr(.links),
        tr(.favorites),
      ]
      return reserved.contains(where: { $0.localizedCaseInsensitiveCompare(key) == .orderedSame })
        ? tr(.namedGroup, key) : key
    }
  }
  var base: [String] { Self.builtInScopes }
  @Published private(set) var groups: [String] = []
  var found: [Clip] {
    let candidates = items.filter { item in
      let match: Bool
      switch scope {
      case "最近": match = true
      case "图片": match = item.image
      case "链接": match = item.isLink
      case Shelf.pinnedScope: match = item.pinned
      case "收藏": match = item.starred
      default: match = item.folders.contains(scope)
      }
      return match
        && (query.isEmpty || item.text.localizedCaseInsensitiveContains(query)
          || item.origin.localizedCaseInsensitiveContains(query)
          || item.displayOrigin.localizedCaseInsensitiveContains(query)
          || (item.alias?.localizedCaseInsensitiveContains(query) ?? false)
          || item.folders.contains(where: { $0.localizedCaseInsensitiveContains(query) }))
    }
    return candidates.filter(\.pinned) + candidates.filter { !$0.pinned }
  }
  @Published var unsaved = false
  let writer: FavoriteWriter
  init(_ url: URL, deferRead: Bool = false) {
    file = url
    writer = FavoriteWriter(url)
    if !deferRead {
      load(Favorites.io.sync { try? Favorites.read(url) })
    }
  }
  func load(_ records: FavoriteLibrary?) {
    guard let records else {
      failed = true
      message = tr(.readFailed)
      return
    }
    items = records.clips
    groups = records.groups.sorted()
  }
  // Only the relative order of events in this process matters. The stored array
  // already has the right order after a restart, even if the system clock changed.
  private(set) var sequence: UInt64 = 0
  private var arrivals: [UUID: UInt64] = [:]
  private(set) var clearedThrough: UInt64 = 0
  func reserveArrival() -> UInt64 {
    sequence += 1
    return sequence
  }
  func clearPendingArrivals(through boundary: UInt64) { clearedThrough = boundary }

  @discardableResult func record(_ entry: Clip, arrival: UInt64? = nil) -> Clip? {
    let order = arrival ?? reserveArrival()
    guard order > clearedThrough else { return nil }
    var copy = entry
    var next = items
    if let i = next.firstIndex(where: { $0.matches(entry) }) {
      // A duplicate copied after this TIFF started must keep its newer position and source.
      guard (arrivals[next[i].id] ?? 0) < order else { return nil }
      copy = next.remove(at: i)
      copy.when = entry.when
      copy.origin = entry.origin
      copy.bundleID = entry.bundleID
    }
    let index =
      arrival == nil ? 0 : (next.firstIndex { (arrivals[$0.id] ?? 0) < order } ?? next.count)
    next.insert(copy, at: index)
    arrivals[copy.id] = order
    let limited = bounded(next)
    if limited.count < next.count {
      let retained = Set(limited.map(\.id))
      arrivals = arrivals.filter { retained.contains($0.key) }
      if next.contains(where: { $0.image && !retained.contains($0.id) }) {
        Thumbnails.shared.purge()
      }
    }
    items = limited
    if let preview, !found.contains(where: { $0.id == preview }) { self.preview = nil }
    return arrivals[copy.id] == order ? copy : nil
  }
  func reconcileSelection() {
    let visible = found
    if let preview, !visible.contains(where: { $0.id == preview }) { self.preview = nil }
    if !visible.contains(where: { $0.id == selected }) { selected = visible.first?.id }
    let ids = Set(items.map(\.id))
    arrivals = arrivals.filter { ids.contains($0.key) }
  }
  private func bounded(_ list: [Clip]) -> [Clip] {
    var used = 0
    var count = 0
    return list.filter { item in
      if item.kept { return true }
      count += 1
      used += item.size
      return count <= 100 && used <= 72 * 1024 * 1024
    }
  }
  @discardableResult func change(
    catalog: [String]? = nil, renaming: (from: String, to: String)? = nil,
    _ action: (inout [Clip]) -> Void
  ) -> Bool {
    var next = items
    action(&next)
    for i in next.indices where !next[i].starred { next[i].dialSlot = nil }
    let retained = next.filter(\.kept)
    if retained.reduce(0, { $0 + $1.size }) > Favorites.maxBytes {
      message = tr(.full)
      return false
    }
    guard !failed else {
      message = tr(.readOnly)
      return false
    }
    let library = FavoriteLibrary(retained, groups: catalog ?? groups)
    if !sample {
      unsaved = false
      writer.submit(library) { [weak self] in
        self?.unsaved = true
        self?.message = tr(.saveFailed)
      }
    }
    let limited = bounded(next)
    if limited.count < items.count { Thumbnails.shared.purge() }
    items = limited
    if groups != library.groups { groups = library.groups }
    if let renaming {
      if scope == renaming.from { scope = renaming.to }
      if historyScope == renaming.from { historyScope = renaming.to }
    }
    if !(base + groups).contains(historyScope) { historyScope = "最近" }
    if !(base + groups).contains(scope) { scope = board ? "收藏" : "最近" }
    reconcileSelection()
    message = ""
    return true
  }
  func edit(_ id: UUID, _ action: (inout Clip) -> Void) {
    change { list in if let idx = list.firstIndex(where: { $0.id == id }) { action(&list[idx]) } }
  }
  static func piTitle(_ title: String?) -> Bool {
    guard let t = title?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
    return ["π - ", "pi - ", "π — ", "pi — "].contains { t.hasPrefix($0) && t.count > $0.count }
  }
  static func pasteKey(target: String, image: Bool, multiline: Bool, terminalImage: Bool)
    -> CGEventFlags?
  {
    let terminal = [
      "com.mitchellh.ghostty", "com.apple.terminal", "com.googlecode.iterm2",
      "dev.warp.warp-stable", "dev.warp.warp-preview", "net.kovidgoyal.kitty", "org.alacritty",
      "com.github.wez.wezterm", "com.googlecode.iterm2.nightly", "org.alacritty.alacritty",
      "co.zeit.hyper", "com.github.tabby", "com.googlecode.iterm2beta",
    ].contains(target.lowercased())
    if terminal && multiline { return nil }
    if terminal && image {
      return target == "com.mitchellh.ghostty" && terminalImage ? .maskControl : nil
    }
    return .maskCommand
  }
  func move(_ d: Int) {
    defer { if preview != nil { preview = selected } }
    if board && abs(d) == 3 {
      let grid = dial
      guard let i = grid.firstIndex(where: { $0?.id == selected }) else { return }
      let target = i + d
      if grid.indices.contains(target), let next = grid[target] { selected = next.id }
      return
    }
    let list = board ? dial.compactMap { $0 } : found
    guard !list.isEmpty else { return }
    let n = list.firstIndex(where: { $0.id == selected }) ?? (d > 0 ? -1 : 0)
    let i = n + d

    selected = list[((i % list.count) + list.count) % list.count].id
  }
  func choose(_ copy: Bool = false) {
    if let v = found.first(where: { $0.id == selected }) ?? found.first { onPaste?(v, copy) }
  }
}

extension Shelf {
  func star(_ id: UUID) {
    edit(id) { x in
      x.starred.toggle()
      if !x.starred {
        x.folders = []
        x.alias = nil
        x.dialSlot = nil
      }
    }
  }
  // Reserve a position for the first page. A displaced favorite remains saved.
  func reserve(_ id: UUID, at slot: Int?) {
    guard items.contains(where: { $0.id == id }) else { return }
    if let slot, !(1...9).contains(slot) { return }
    change { list in
      for i in list.indices {
        if list[i].id == id {
          list[i].dialSlot = slot
          if slot != nil { list[i].starred = true }
        } else if let slot, list[i].dialSlot == slot {
          list[i].dialSlot = nil
        }
      }
    }
  }
  var dial: [Clip?] {
    var first = [Clip?](repeating: nil, count: 9)
    var spare = [Clip]()
    for item in found {
      if let key = item.dialSlot, (1...9).contains(key), first[key - 1] == nil {
        first[key - 1] = item
      } else {
        spare.append(item)
      }
    }
    var rest = spare.makeIterator()
    for index in first.indices where first[index] == nil { first[index] = rest.next() }
    while let next = rest.next() { first.append(next) }
    return first
  }
  func page(in entries: [Clip?]) -> Int {
    guard let id = selected else { return 0 }
    return (entries.firstIndex(where: { $0?.id == id }) ?? 0) / 9
  }
  func turnPage(_ d: Int) {
    defer { if preview != nil { preview = selected } }
    let pages = dial
    let p = page(in: pages) + d
    if p < 0 || p * 9 >= pages.count { return }
    if let item = pages.dropFirst(p * 9).compactMap({ $0 }).first { selected = item.id }
  }
  func filter(_ new: String) {
    if scope != new { preview = nil }
    scope = new
    selected = board ? dial.compactMap { $0 }.first?.id : found.first?.id
  }
}
