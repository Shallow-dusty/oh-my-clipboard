import AppKit
import Foundation

@MainActor func verifyLocalization() throws {
  let ui = Interface.shared
  let original = ui.choice
  defer { ui.choice = original }
  ui.checkTables()
  let suite = "OhMyClipboard.Tests." + UUID().uuidString
  let prefs = UserDefaults(suiteName: suite)!
  defer { prefs.removePersistentDomain(forName: suite) }
  precondition(AppLanguage.saved(in: prefs) == .system)
  precondition(AppLanguage.match(["zh-Hans-CN", "en"]) == .chinese)
  precondition(AppLanguage.match(["en-US", "zh-Hans"]) == .english)
  precondition(AppLanguage.match(["fr-FR"]) == .english)

  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: dir) }
  let model = Shelf(dir.appendingPathComponent("user.plist"))
  let custom = Clip(
    text: "hello 你好 100% %@", alias: "收藏 · Title", origin: "QA", dialSlot: 1, starred: true,
    pinned: true, folders: ["Travel", "置顶", "Images"])
  let ordinary = Clip(text: "A\nB", origin: "QA")
  precondition(model.change { $0 = [custom, ordinary] })
  precondition(model.writer.flush())
  let before = try Data(contentsOf: model.file)
  model.query = "Title"
  model.filter("收藏")
  model.boardLayout = .wheel
  model.theme = .darkroom
  model.onLanguageChange = { choice in prefs.set(choice.rawValue, forKey: Interface.preference) }
  model.directTarget = true
  model.targetBundle = "com.mitchellh.ghostty"
  for choice in [AppLanguage.chinese, .english, .chinese, .system] {
    model.selectLanguage(choice)
    precondition(ui.choice == choice)
    if prefs.string(forKey: Interface.preference) != nil {
      precondition(AppLanguage.saved(in: prefs) == choice)
    }
    precondition(model.found.map(\.id) == [custom.id] && model.scope == "收藏")
    precondition(model.items.first?.title == custom.alias && model.items.first?.text == custom.text)
    precondition(model.boardLayout == .wheel && model.theme == .darkroom && custom.dialSlot == 1)
    precondition(model.groups.sorted() == custom.folders.sorted())
    precondition(!model.canPaste(ordinary) && model.canPaste(custom))
    precondition(model.slotLabel(1) != "⌘1" && model.slotLabel(2) == "⌘2")
    precondition(tr(.selected, ordinary.text).contains(ordinary.text))
    precondition(tr(.selected, custom.text).contains(custom.text))
    precondition(
      custom.nameAction == tr(.renameFavorite) && ordinary.nameAction == tr(.favoriteAndName))
    precondition(
      custom.favoriteAction == tr(.removeFavorite) + "…"
        && ordinary.favoriteAction == tr(.addFavorite))
    let en = ui.language == .english
    precondition(tr(.openSettings) == (en ? "Open Settings…" : "打开设置…"))
    precondition(PasteTheme.darkroom.label == (en ? "Darkroom" : "暗房"))
    precondition(ClipStyle.board.label == (en ? "Favorites" : "收藏夹"))
    precondition(tr(.minutes, 8) == (en ? "8 min ago" : "8 分钟前"))
    precondition(ScreenShot.name(Date()).hasPrefix(en ? "Screenshot " : "截屏 "))
    precondition(InkTool.mask.label == (en ? "Redact" : "实心遮盖"))
    precondition(Shelf.scopeTitle(Shelf.pinnedScope) != Shelf.scopeTitle("置顶"))
    if en { precondition(Shelf.scopeTitle("图片") != Shelf.scopeTitle("Images")) }
    let req = ClearRequest(kind: .history, ids: [custom.id], through: 0)
    precondition(req.title == tr(.clearHistoryOne))
    precondition(!req.detail.isEmpty)
  }
  precondition(model.writer.flush())
  let after = try Data(contentsOf: model.file)
  precondition(after == before)
  print(
    "PASS system default, persisted override, English/Chinese labels, shortcut and alias integrity, byte-identical saved data"
  )
}
