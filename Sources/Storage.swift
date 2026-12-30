import Foundation
import os

// Keep the catalog (including empty groups) and membership changes in one atomic write.
// The legacy file is a top-level [Clip]. Read it without modifying it until the next edit.
struct FavoriteLibrary: Codable, Sendable {
  let version: Int
  let groups: [String]
  let clips: [Clip]
  init(_ clips: [Clip], groups: [String] = []) {
    version = 1
    self.clips = clips
    self.groups = Set(groups).union(clips.flatMap(\.folders)).sorted()
  }
  static func decode(_ data: Data) throws -> FavoriteLibrary {
    let decoder = PropertyListDecoder()
    if let old = try? decoder.decode([Clip].self, from: data) { return FavoriteLibrary(old) }
    let library = try decoder.decode(FavoriteLibrary.self, from: data)
    let names = Set(library.groups)
    guard library.version == 1, names.count == library.groups.count,
      library.clips.allSatisfy({ names.isSuperset(of: $0.folders) })
    else { throw CocoaError(.fileReadCorruptFile) }
    return library
  }
}

enum Favorites {
  static let maxBytes = 256 * 1024 * 1024
  static let io = DispatchQueue(label: "local.quickpaste.glass.favorites", qos: .utility)

  static func prepare(_ directory: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let info = try fm.attributesOfItem(atPath: directory.path)
    guard info[.type] as? FileAttributeType == .typeDirectory,
      (info[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid()
    else { throw CocoaError(.fileWriteNoPermission) }
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
  }
  static func protect(_ file: URL) throws {
    var url = file
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }
  static func read(_ file: URL) throws -> FavoriteLibrary {
    let fm = FileManager.default
    let info: [FileAttributeKey: Any]
    do { info = try fm.attributesOfItem(atPath: file.path) } catch CocoaError.fileReadNoSuchFile {
      return FavoriteLibrary([])
    } catch CocoaError.fileNoSuchFile { return FavoriteLibrary([]) }
    guard info[.type] as? FileAttributeType == .typeRegular,
      (info[.size] as? NSNumber)?.int64Value ?? 0 <= 400 * 1024 * 1024
    else { throw CocoaError(.fileReadCorruptFile) }
    try prepare(file.deletingLastPathComponent())
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    try protect(file)
    let library = try FavoriteLibrary.decode(Data(contentsOf: file, options: .mappedIfSafe))
    let clips = library.clips
    guard Set(library.groups).isDisjoint(with: Shelf.builtInScopes),
      library.groups.allSatisfy({ !$0.isEmpty && $0.count <= 32 }),
      Set(clips.map(\.id)).count == clips.count,
      clips.allSatisfy({ $0.kept && ($0.png.map { Media.validPNG($0) } ?? true) }),
      clips.reduce(0, { $0 + $1.size }) <= maxBytes
    else { throw CocoaError(.fileReadCorruptFile) }
    return library
  }
  static func save(_ library: FavoriteLibrary, to file: URL) throws {
    let dir = file.deletingLastPathComponent()
    try prepare(dir)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let data = try encoder.encode(library)
    let tmp = dir.appendingPathComponent(".favorites-\(UUID().uuidString).tmp")
    let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw POSIXError(.EIO) }
    let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try protect(tmp)
    try stream.write(contentsOf: data)
    try stream.synchronize()
    try stream.close()
    guard rename(tmp.path, file.path) == 0 else { throw POSIXError(.EIO) }
  }
}

// Only the newest pending snapshot is needed. An in-flight write always finishes first.
final class FavoriteWriter: Sendable {
  private struct Pending: Sendable {
    var generation = 0
    var library: FavoriteLibrary?
  }
  private let pending = OSAllocatedUnfairLock(initialState: Pending())
  private let failed = OSAllocatedUnfairLock(initialState: false)
  private let file: URL
  init(_ file: URL) { self.file = file }
  func submit(_ library: FavoriteLibrary, onFailure: @escaping @MainActor @Sendable () -> Void) {
    let version = pending.withLock { state in
      state.generation += 1
      state.library = library
      return state.generation
    }
    Favorites.io.async { [self] in
      guard
        let snapshot = pending.withLock({ state -> FavoriteLibrary? in
          guard state.generation == version else { return nil }
          defer { state.library = nil }
          return state.library
        })
      else { return }
      do {
        try Favorites.save(snapshot, to: file)
        failed.withLock { $0 = false }
      } catch {
        failed.withLock { $0 = true }
        DispatchQueue.main.async { [self] in
          if pending.withLock({ $0.generation == version }) { onFailure() }
        }
      }
    }
  }
  @discardableResult func flush() -> Bool { Favorites.io.sync { !failed.withLock { $0 } } }
}

final class InstanceLock {
  private let descriptor: Int32
  init?(directory: URL) {
    do { try Favorites.prepare(directory) } catch { return nil }
    let fd = open(
      directory.appendingPathComponent(".instance.lock").path,
      O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0 else { return nil }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      close(fd)
      return nil
    }
    descriptor = fd
  }
  deinit { close(descriptor) }
}
