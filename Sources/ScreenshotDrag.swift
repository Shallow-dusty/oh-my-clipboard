import AppKit

// File-only destinations (including Electron composers) need a readable URL
// during drag-enter. Offer a single pasteboard item so one image never becomes
// two attachments. Only actual drags create a file.
final class ScreenshotDrag: NSObject, NSPasteboardWriting {
  static let lifetime: TimeInterval = 3600
  static var root: URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(
      "OhMyClipboard-Drag", isDirectory: true)
  }
  let url: URL
  private let png: Data

  @MainActor init(_ png: Data, when: Date, directory: URL = ScreenshotDrag.root) throws {
    let fm = FileManager.default
    let permissions: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    try fm.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: permissions)
    guard Self.isPrivateDirectory(directory) else { throw CocoaError(.fileWriteNoPermission) }
    let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: permissions)
    let file = folder.appendingPathComponent(ScreenShot.name(when))
    do {
      let fd = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
      guard fd >= 0 else { throw POSIXError(.EIO) }
      let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      try output.write(contentsOf: png)
      try output.close()
    } catch {
      Self.remove(file)
      throw error
    }
    self.url = file
    self.png = png
    super.init()
  }

  func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
    [.fileURL, .png, .tiff]
  }
  func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard)
    -> NSPasteboard.WritingOptions
  {
    type == .tiff ? .promised : []
  }
  func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
    switch type {
    case .fileURL: return url.absoluteString
    case .png: return png
    case .tiff: return NSImage(data: png)?.tiffRepresentation
    default: return nil
    }
  }

  func finish(accepted: Bool) {
    if accepted {
      Self.schedule(url, after: Self.lifetime)
    } else {
      Self.remove(url)
    }
  }

  private static func isPrivateDirectory(_ url: URL) -> Bool {
    guard let stats = try? FileManager.default.attributesOfItem(atPath: url.path) else {
      return false
    }
    return stats[.type] as? FileAttributeType == .typeDirectory
      && (stats[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid()
      && (stats[.posixPermissions] as? NSNumber)?.intValue == 0o700
  }

  private static func remove(_ file: URL) {
    // Never recursively remove a directory. A recipient may already have moved the file.
    let folder = file.deletingLastPathComponent()
    guard isPrivateDirectory(folder.deletingLastPathComponent()), isPrivateDirectory(folder) else {
      return
    }
    unlink(file.path)
    rmdir(folder.path)
  }
  private static func schedule(_ url: URL, after delay: TimeInterval) {
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) {
      remove(url)
    }
  }

  // A quit or crash interrupts scheduled removal. On the next launch, only
  // touch our own private UUID folders and files matching our screenshot names.
  static func resumeCleanup(in directory: URL = root, now: Date = Date()) {
    let fm = FileManager.default
    guard isPrivateDirectory(directory),
      let folders = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    else { return }
    for folder in folders
    where UUID(uuidString: folder.lastPathComponent) != nil && isPrivateDirectory(folder) {
      guard
        let files = try? fm.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: [.creationDateKey])
      else { continue }
      if files.isEmpty { rmdir(folder.path) }
      for file in files
      where
        (file.lastPathComponent.hasPrefix("截屏 ") || file.lastPathComponent.hasPrefix("Screenshot "))
        && file.pathExtension == "png"
      {
        guard let created = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate
        else { continue }
        let remaining = lifetime - max(0, now.timeIntervalSince(created))
        if remaining <= 0 { remove(file) } else { schedule(file, after: remaining) }
      }
    }
  }
}
