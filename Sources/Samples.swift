import AppKit
import ImageIO
import UniformTypeIdentifiers

private enum SamplePhotos {
  // Signed applications use their sealed resources. The two test executables live in build/.
  static func load(_ key: String) -> Data? {
    let bundle = Bundle.main
    let folder: URL?
    if bundle.bundleURL.pathExtension == "app" {
      folder = bundle.resourceURL
    } else {
      folder = bundle.executableURL?.deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources", isDirectory: true)
    }
    guard let file = folder?.appendingPathComponent("Samples/\(key).jpg"),
      let source = CGImageSourceCreateWithURL(file as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    let out = NSMutableData()
    guard
      let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? out as Data : nil
  }
}

@MainActor extension Shelf {
  static func sandbox() -> Shelf {
    let s = Shelf(
      FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("examples.plist"))
    s.sample = true
    s.resetSamples()
    return s
  }

  func resetSamples() {
    guard sample else { return }
    func photo(_ key: String, _ name: String, favorite: Bool = true) -> Clip? {
      guard let png = SamplePhotos.load(key) else { return nil }
      return Clip(
        png: png, alias: name, origin: "截屏", starred: favorite,
        folders: favorite ? [tr(.scenery)] : [])
    }
    let rows: [(Int, Clip?)] = [
      (
        7400,
        Clip(
          bundleID: "com.apple.mobilenotes", text: tr(.noteText), origin: tr(.notes), starred: true,
          pinned: true, folders: [tr(.journey)])
      ),
      (18, photo("coast", tr(.train))),
      (76, Clip(bundleID: "com.apple.Maps", text: tr(.mapText), origin: tr(.maps))),
      (123, photo("alp", tr(.peak))),
      (298, Clip(text: "#347D91", origin: tr(.colorMeter), starred: true, folders: [tr(.colors)])),
      (460, photo("hills", tr(.hills))),
      (
        560,
        Clip(
          bundleID: "com.apple.Safari", text: "https://developer.apple.com/design/",
          alias: "Apple Design", origin: "Safari", starred: true, folders: [tr(.design)])
      ),
      (900, photo("falls", tr(.falls))),
      (
        1200,
        Clip(bundleID: "com.apple.Terminal", text: "git log --oneline -8", origin: tr(.terminal))
      ),
      (
        1850,
        Clip(
          bundleID: "com.apple.dt.Xcode", text: "let iso = 100", origin: "Xcode", starred: true,
          folders: [tr(.dev)])
      ),
      (
        3120,
        Clip(
          bundleID: "com.apple.mail", text: tr(.mailText), origin: tr(.mail), starred: true,
          folders: [tr(.journey)])
      ),
    ]
    let examples: [Clip] = rows.compactMap { age, item in
      guard var clip = item else { return nil }
      clip.when = Date().addingTimeInterval(-Double(age))
      return clip
    }
    load(FavoriteLibrary(examples))
    selected = items.first?.id
    query = ""
    scope = "最近"
    style = .list
  }
}
