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
        png: png, alias: name, origin: "截屏", starred: favorite, folders: favorite ? ["风景"] : [])
    }
    let rows: [(Int, Clip?)] = [
      (
        7400,
        Clip(
          bundleID: "com.apple.mobilenotes", text: "等第一班电车经过海边，再按快门。", origin: "备忘录", starred: true,
          pinned: true, folders: ["旅途"])
      ),
      (18, photo("coast", "海岸列车")),
      (76, Clip(bundleID: "com.apple.Maps", text: "七里滨海岸 · 神奈川县镰仓市", origin: "地图")),
      (123, photo("alp", "雪山初照")),
      (298, Clip(text: "#347D91", origin: "数码测色计", starred: true, folders: ["色彩"])),
      (460, photo("hills", "金色山丘")),
      (
        560,
        Clip(
          bundleID: "com.apple.Safari", text: "https://developer.apple.com/design/",
          alias: "Apple Design", origin: "Safari", starred: true, folders: ["设计"])
      ),
      (900, photo("falls", "林间瀑布")),
      (1200, Clip(bundleID: "com.apple.Terminal", text: "git log --oneline -8", origin: "终端")),
      (
        1850,
        Clip(
          bundleID: "com.apple.dt.Xcode", text: "let iso = 100", origin: "Xcode", starred: true,
          folders: ["开发"])
      ),
      (
        3120,
        Clip(
          bundleID: "com.apple.mail", text: "周四下午三点，一起看旅行样片。", origin: "邮件", starred: true,
          folders: ["旅途"])
      ),
    ]
    items = rows.compactMap { age, item in
      guard var clip = item else { return nil }
      clip.when = Date().addingTimeInterval(-Double(age))
      return clip
    }
    selected = items.first?.id
    query = ""
    scope = "最近"
    style = .list
  }
}
