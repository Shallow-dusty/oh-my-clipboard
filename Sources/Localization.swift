import Foundation
import Observation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable {
  case system
  case chinese = "zh-Hans"
  case english = "en"
  var id: String { rawValue }
  var resolved: AppLanguage {
    guard self == .system else { return self }
    return Self.match(Locale.preferredLanguages)
  }
  @MainActor static func saved(in defaults: UserDefaults) -> AppLanguage {
    defaults.string(forKey: Interface.preference).flatMap(Self.init(rawValue:)) ?? .system
  }
  static func match(_ preferred: [String]) -> AppLanguage {
    for entry in preferred {
      switch Locale(identifier: entry).language.languageCode?.identifier {
      case "zh": return .chinese
      case "en": return .english
      default: continue
      }
    }
    return .english
  }
  @MainActor var label: String {
    switch self {
    case .system: tr(.systemLanguage)
    case .chinese: "简体中文"
    case .english: "English"
    }
  }
}

// Only application copy passes through these keys. User text, aliases, group
// names, serialized theme values, and clipboard type identifiers are not keys.
enum CopyKey: String, CaseIterable {

  // Panel actions
  case copyOnly, copyToClipboard, previewItem, closePreview, pin, unpin, addFavorite
  case removeFavorite, favoriteAndName, nameFavorite, renameFavorite, favoriteAndGroup
  case manageGroups, multiGroup, newGroup, assignShortcut, favoriteAndAssign, shortcutScope
  case slotTaken, removeShortcut, deleteItem, deleteSaved, deleteTitle, deleteBody
  case deleteSavedBody, delete, removeTitle, removeBody, remove, cancel, save, saveFavorite
  case nameField, nameTip, newGroupField, createAndAdd, moreActions

  // Panel and filters
  case allHistory, allFavorites, images, links, pinned, favorites, namedGroup, filter
  case previousPage, nextPage, list, film, grid, wheel, favoritesLayout, assigned, useCurrent
  case useItem, searchHistory, searchFavorites, clearSearch, noMatch, emptyFavorites
  case emptyFilter, paused, emptyHistory, clearFilter, favoriteHint, copyHint, image, now
  case minutes, hours, select, paste, copy, pause, start, resume, pasteTip, moveTip, moveLabel

  // Favorite groups
  case groupsButton, groupManager, createGroup, create, renameGroup, renameNamedGroup, viewGroup,
    deleteGroup, deleteGroupTitle, deleteGroupDetail, duplicateGroup, missingGroupItem, noGroups,
    createGroupHint, groupSafety, emptyGroup, emptyGroupHint, removeFromGroup, clearGroup,
    clearGroupTitle, clearGroupOne, clearGroupMany, clearGroupTip

  // Clearing
  case clearHistory, clearFavorites, clearHistoryOne, clearHistoryMany, clearFavoritesOne
  case clearFavoritesMany, clearHistoryDetail, clearFavoritesDetail, clearHistoryTip
  case clearFavoritesTip

  // Preferences and menus
  case settings, openSettings, settingsTitle, menuIcon, menuIconHint, shotToggle
  case shotToggleHint, resetPosition, resetPositionShort, resetPositionHint, appearance, glass
  case ticket, darkroom, material, regularGlass, clearGlass, standardStyle, clearStyle
  case language, systemLanguage, fullMenu, quit, quitShort, showPanel, sample, live, sampleTip
  case resetDemo, alreadyRunning, selected, build, registered, oneClick, oneClickOn
  case oneClickOff, retryHotkey, enableHotkey, allowControl, allApps, someApps, notAllowed
  case directScope, piSetting, revealFile, endTrial, copyFailed, copied, copiedNoAccess
  case manual, noFile, hotkeyConflict, welcomeLine, welcomeInfo, favoritesOnly

  // Storage
  case longName, readFailed, full, readOnly, saveFailed, unsaved, groupError, unsavedTitle
  case unsavedBody, back, quitAnyway

  // Screenshots and annotations
  case screenshot, markupSource, thumbnailTitle, thumbnailLabel, thumbnailHelp, dragFailed
  case overSize, openMarkup, saveAs, copyImage, removeDetails, confirmRemove, hideThumbnail
  case disableThumbnail, discardTitle, discardBody, keepEditing, discard, pen, arrow, box
  case mask, markup, color, undo, fit, zoom, done, finishCopy, markupFailed, ok

  // Synthetic examples
  case scenery, journey, notes, noteText, train, mapText, maps, peak, colorMeter, colors
  case hills, design, falls, terminal, dev, mailText, mail
}

@MainActor @Observable final class Interface {
  static let shared = Interface()
  static let preference = "InterfaceLanguage"
  var choice: AppLanguage = .system {
    didSet { refresh() }
  }
  private(set) var language: AppLanguage = AppLanguage.system.resolved
  private(set) var locale = Locale(identifier: AppLanguage.system.resolved.rawValue)
  func refresh() {
    let resolved = choice.resolved
    guard language != resolved else { return }
    language = resolved
    locale = Locale(identifier: resolved.rawValue)
  }
  private let tables: [AppLanguage: [String: String]]

  private init() {
    let bundle = Bundle.main
    let resources: URL
    if bundle.bundleURL.pathExtension == "app" {
      resources = bundle.resourceURL!
    } else {
      resources = bundle.executableURL!.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources", isDirectory: true)
    }
    var loaded = [AppLanguage: [String: String]]()
    for language in [AppLanguage.chinese, .english] {
      let file = resources.appendingPathComponent(language.rawValue + ".lproj/Localizable.strings")
      guard let data = try? Data(contentsOf: file),
        let labels = try? PropertyListSerialization.propertyList(from: data, format: nil)
          as? [String: String]
      else { continue }
      loaded[language] = labels
    }
    tables = loaded
  }
  func string(_ key: CopyKey) -> String {
    tables[language]?[key.rawValue] ?? tables[.chinese]?[key.rawValue] ?? key.rawValue
  }
  #if SELF_TEST
    func checkTables() {
      let keys = Set(CopyKey.allCases.map(\.rawValue))
      for language in [AppLanguage.chinese, .english] {
        guard let table = tables[language] else {
          preconditionFailure("Missing language resources")
        }
        precondition(Set(table.keys) == keys && table.values.allSatisfy { !$0.isEmpty })
      }
      print("PASS", keys.count, "bilingual interface strings")
    }
  #endif
}

@MainActor func tr(_ key: CopyKey, _ arguments: CVarArg...) -> String {
  let value = Interface.shared.string(key)
  if arguments.isEmpty { return value }
  return String(format: value, locale: Interface.shared.locale, arguments: arguments)
}

extension Shelf {
  func selectLanguage(_ choice: AppLanguage) {
    guard Interface.shared.choice != choice else { return }
    Interface.shared.choice = choice
    if sample { resetSamples() }
    notice = ""
    if failed {
      message = tr(.readFailed)
    } else if unsaved {
      message = tr(.unsaved)
    } else {
      message = ""
    }
    onLanguageChange?(choice)
  }
}

struct LanguagePicker: View {
  @ObservedObject var shelf: Shelf
  var body: some View {
    Picker(
      tr(.language),
      selection: Binding(get: { Interface.shared.choice }, set: { shelf.selectLanguage($0) })
    ) {
      ForEach(AppLanguage.allCases) { option in Text(option.label).tag(option) }
    }
  }
}
