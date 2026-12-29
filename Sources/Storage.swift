import Foundation
import os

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
  static func read(_ file: URL) throws -> [Clip] {
    let fm = FileManager.default
    let info: [FileAttributeKey: Any]
    do { info = try fm.attributesOfItem(atPath: file.path) } catch CocoaError.fileReadNoSuchFile {
      return []
    } catch CocoaError.fileNoSuchFile { return [] }
    guard info[.type] as? FileAttributeType == .typeRegular,
      (info[.size] as? NSNumber)?.int64Value ?? 0 <= 400 * 1024 * 1024
    else { throw CocoaError(.fileReadCorruptFile) }
    try prepare(file.deletingLastPathComponent())
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    try protect(file)
    let clips = try PropertyListDecoder().decode(
      [Clip].self, from: Data(contentsOf: file, options: .mappedIfSafe))
    guard Set(clips.map(\.id)).count == clips.count,
      clips.allSatisfy({ $0.kept && ($0.png.map { Media.validPNG($0) } ?? true) }),
      clips.reduce(0, { $0 + $1.size }) <= maxBytes
    else { throw CocoaError(.fileReadCorruptFile) }
    return clips
  }
  static func save(_ clips: [Clip], to file: URL) throws {
    let dir = file.deletingLastPathComponent()
    try prepare(dir)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    let data = try encoder.encode(clips)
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
    var clips: [Clip]?
  }
  private let pending = OSAllocatedUnfairLock(initialState: Pending())
  private let failed = OSAllocatedUnfairLock(initialState: false)
  private let file: URL
  init(_ file: URL) { self.file = file }
  func submit(_ clips: [Clip], onFailure: @escaping @MainActor @Sendable () -> Void) {
    let version = pending.withLock { state in
      state.generation += 1
      state.clips = clips
      return state.generation
    }
    Favorites.io.async { [self] in
      guard
        let snapshot = pending.withLock({ state -> [Clip]? in
          guard state.generation == version else { return nil }
          defer { state.clips = nil }
          return state.clips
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
