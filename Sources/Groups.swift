import SwiftUI

enum GroupEdit: Equatable {
  case create
  case rename(String)
}

extension Shelf {
  var currentGroup: String? { groups.contains(scope) ? scope : nil }

  func groupCounts() -> [String: Int] {
    var counts = [String: Int]()
    for clip in items where clip.starred {
      for name in Set(clip.folders) { counts[name, default: 0] += 1 }
    }
    return counts
  }

  private func groupName(_ input: String, replacing old: String? = nil) -> String? {
    let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.count <= 32, !base.contains(name),
      name.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    else {
      message = tr(.groupError)
      return nil
    }
    if groups.contains(where: { $0 != old && $0.caseInsensitiveCompare(name) == .orderedSame }) {
      message = tr(.duplicateGroup)
      return nil
    }
    return name
  }

  // Creating an empty group and creating one from a record use the same validation.
  // A duplicate name never toggles an existing membership.
  @discardableResult func createGroup(_ input: String, adding id: UUID? = nil) -> Bool {
    guard let name = groupName(input) else { return false }
    if let id, !items.contains(where: { $0.id == id }) {
      message = tr(.missingGroupItem)
      return false
    }
    return change(catalog: groups + [name]) { list in
      if let id, let i = list.firstIndex(where: { $0.id == id }) {
        list[i].starred = true
        list[i].folders.append(name)
      }
    }
  }

  @discardableResult func renameGroup(_ old: String, to input: String) -> Bool {
    guard groups.contains(old), let name = groupName(input, replacing: old) else { return false }
    if name == old {
      message = ""
      return true
    }
    return change(catalog: groups.map { $0 == old ? name : $0 }, renaming: (old, name)) { list in
      for i in list.indices where list[i].folders.contains(old) {
        list[i].folders = list[i].folders.map { $0 == old ? name : $0 }
      }
    }
  }

  // Group operations only modify memberships, never ownership of the favorite itself.
  @discardableResult func deleteGroup(_ name: String) -> Bool {
    guard groups.contains(name) else { return false }
    return change(catalog: groups.filter { $0 != name }) { list in
      for i in list.indices { list[i].folders.removeAll { $0 == name } }
    }
  }

  @discardableResult func setMembership(_ id: UUID, in name: String, included: Bool) -> Bool {
    guard groups.contains(name), let item = items.first(where: { $0.id == id }) else {
      return false
    }
    if item.folders.contains(name) == included { return true }
    return change { list in
      guard let i = list.firstIndex(where: { $0.id == id }) else { return }
      if included {
        list[i].starred = true
        list[i].folders.append(name)
      } else {
        list[i].folders.removeAll { $0 == name }
      }
    }
  }

  func createAndAdd(_ id: UUID) {
    guard createGroup(folder, adding: id) else { return }
    folder = ""
    addTo = nil
  }

  func openGroups() {
    cancelEdits()
    managingGroups = true
  }
  func beginGroupEdit(_ edit: GroupEdit) {
    guard !confirming else { return }
    if !failed && !unsaved { message = "" }
    switch edit {
    case .create: folder = ""
    case .rename(let name): folder = name
    }
    groupEdit = edit
  }
  func saveGroupEdit() {
    guard let edit = groupEdit else { return }
    let saved: Bool
    switch edit {
    case .create: saved = createGroup(folder)
    case .rename(let name): saved = renameGroup(name, to: folder)
    }
    if saved {
      groupEdit = nil
      folder = ""
    }
  }
  func askDeleteGroup(_ name: String) {
    guard groups.contains(name), groupEdit == nil, !confirming else { return }
    confirmSelected = false
    pendingGroupDeletion = name
  }
  func visitGroup(_ name: String) {
    guard groups.contains(name) else { return }
    cancelEdits()
    query = ""
    filter(name)
  }

  // Escape backs out of an inner operation before leaving the manager.
  func dismissInteraction() {
    if pendingGroupDeletion != nil {
      pendingGroupDeletion = nil
      confirmSelected = false
    } else if managingGroups && groupEdit != nil {
      groupEdit = nil
      folder = ""
      if !failed && !unsaved { message = "" }
    } else {
      cancelEdits()
    }
  }
}

struct GroupManager: View {
  @ObservedObject var shelf: Shelf
  @FocusState private var focused: Bool
  @Environment(\.colorScheme) private var scheme

  private var accent: Color {
    shelf.theme == .glass && scheme == .dark ? Color(rgb: 0x8FC7FF) : shelf.theme.accent
  }
  private var heading: String {
    switch shelf.groupEdit {
    case .create: tr(.createGroup)
    case .rename: tr(.renameGroup)
    case nil: tr(.groupManager)
    }
  }
  var body: some View {
    let counts = shelf.groupCounts()
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Image(systemName: "folder.fill").foregroundStyle(accent)
        Text(heading).font(.headline).lineLimit(1)
        Spacer(minLength: 5)
        if shelf.groupEdit != nil {
          let length = shelf.folder.trimmingCharacters(in: .whitespacesAndNewlines).count
          Text("\(length) / 32").font(.callout).monospacedDigit()
            .foregroundStyle(length > 32 ? Color.red : Color.secondary)
        } else {
          Button {
            shelf.beginGroupEdit(.create)
          } label: {
            Label(tr(.createGroup), systemImage: "plus").padding(.horizontal, 8).frame(height: 28)
          }.buttonStyle(GlassTool()).disabled(shelf.failed)
            .accessibilityIdentifier("groups.create")
          Button {
            shelf.cancelEdits()
          } label: {
            Text(tr(.done)).fontWeight(.medium).padding(.horizontal, 12).frame(height: 28)
          }.buttonStyle(GlassTool(selected: true, raised: true))
            .accessibilityIdentifier("groups.done")
        }
      }.padding(.horizontal, 16).padding(.top, 8).frame(height: 56)
      Divider().padding(.horizontal, 15)
      if let edit = shelf.groupEdit {
        HStack(spacing: 9) {
          TextField(tr(.newGroupField), text: $shelf.folder)
            .textFieldStyle(.roundedBorder).focused($focused)
            .onSubmit { shelf.saveGroupEdit() }
            .accessibilityIdentifier("groups.name")
          Button(tr(.cancel)) { shelf.dismissInteraction() }.buttonStyle(GlassTool())
          Button {
            shelf.saveGroupEdit()
          } label: {
            Text(tr(edit == .create ? .create : .save)).fontWeight(.medium)
              .padding(.horizontal, 10).frame(height: 26)
          }.buttonStyle(GlassTool(selected: true, raised: true))
            .disabled(shelf.folder.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("groups.save")
        }.padding(.horizontal, 16).frame(height: 44)
          .onAppear { focused = true }
      }
      if shelf.groups.isEmpty {
        VStack(spacing: 7) {
          Image(systemName: "folder.badge.plus").font(.system(size: 25)).foregroundStyle(accent)
          Text(tr(.noGroups)).font(.headline)
          Text(tr(.createGroupHint)).font(.callout).foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }.padding(.horizontal, 18).frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollViewReader { reader in
          ScrollView {
            LazyVStack(spacing: 2) {
              ForEach(shelf.groups, id: \.self) { name in
                row(name, count: counts[name, default: 0]).id(name)
              }
            }.padding(.horizontal, 10).padding(.vertical, 6)
          }
          .onChange(of: shelf.groups) { before, after in
            if let added = after.first(where: { !before.contains($0) }) { reader.scrollTo(added) }
          }
        }
        .disabled(shelf.groupEdit != nil)
      }
      Divider().padding(.horizontal, 15)
      let note = shelf.message.isEmpty ? tr(.groupSafety) : shelf.message
      Text(note).font(.system(size: 12)).foregroundStyle(
        shelf.message.isEmpty ? Color.secondary : Color.red
      )
      .lineLimit(2).multilineTextAlignment(.center).help(note).padding(.horizontal, 12)
      .frame(minHeight: 36)
    }
  }
  private func row(_ name: String, count: Int) -> some View {
    let selected =
      shelf.groupEdit == .rename(name) || (shelf.groupEdit == nil && shelf.scope == name)
    return HStack(spacing: 4) {
      Button {
        shelf.visitGroup(name)
      } label: {
        HStack(spacing: 10) {
          Image(systemName: selected ? "folder.fill" : "folder").font(.system(size: 15))
            .foregroundStyle(accent)
          Text(Shelf.scopeTitle(name)).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
            .truncationMode(.middle)
          Spacer(minLength: 8)
          Text("\(count)").font(.system(size: 12, weight: .medium)).monospacedDigit()
            .foregroundStyle(.secondary)
        }.padding(.leading, 13).padding(.trailing, shelf.theme == .ticket ? 30 : 10).frame(
          height: 44
        )
        .contentShape(Rectangle())
      }.buttonStyle(SoftPress()).help(tr(.viewGroup, name))
        .accessibilityLabel(tr(.viewGroup, name)).accessibilityValue(String(count))
      Button {
        shelf.beginGroupEdit(.rename(name))
      } label: {
        Image(systemName: "pencil").frame(width: 30, height: 28)
      }.buttonStyle(GlassTool()).help(tr(.renameGroup)).accessibilityLabel(
        tr(.renameNamedGroup, name)
      )
      .disabled(shelf.failed)
      Button {
        shelf.askDeleteGroup(name)
      } label: {
        Image(systemName: "trash").frame(width: 30, height: 28)
      }.buttonStyle(GlassTool()).help(tr(.deleteGroup)).accessibilityLabel(
        tr(.deleteGroupTitle, name)
      )
      .disabled(shelf.failed)
    }.padding(.trailing, 8).frame(height: 44)
      .background {
        switch shelf.theme {
        case .glass: GlassTile(selected: selected, radius: 11, row: true)
        case .ticket: TicketTile(nature: .link, selected: selected, row: true, film: false)
        case .darkroom: DarkroomTile(selected: selected, row: true)
        }
      }
  }
}
