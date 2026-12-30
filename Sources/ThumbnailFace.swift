import AppKit

final class ThumbnailFace: NSView, NSDraggingSource {
  weak var owner: ScreenshotShelf?
  private var area: NSTrackingArea?
  private var press: NSEvent?
  private var activeWriter: (any NSPasteboardWriting)?
  private var photo: NSRect {
    NSRect(x: 10, y: 10, width: bounds.width - 20, height: bounds.height - 28)
  }
  private var closeRect: NSRect { NSRect(x: 0, y: photo.maxY - 12, width: 22, height: 22) }
  private var optionsRect: NSRect {
    let width: CGFloat = (owner?.cards.count ?? 0) > 1 ? 42 : 28
    return NSRect(x: photo.maxX - width - 6, y: photo.minY + 6, width: width, height: 22)
  }
  override var acceptsFirstResponder: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override init(frame: NSRect) {
    super.init(frame: frame)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    updateLanguage()
  }
  func updateLanguage() {
    setAccessibilityLabel(tr(.thumbnailLabel))
    setAccessibilityHelp(tr(.thumbnailHelp))
  }
  required init?(coder: NSCoder) { fatalError() }
  override func accessibilityPerformPress() -> Bool {
    owner?.preview()
    return true
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area { removeTrackingArea(area) }
    let a = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
      userInfo: nil)
    addTrackingArea(a)
    area = a
  }
  override func mouseEntered(with event: NSEvent) { owner?.hover(true) }
  override func mouseExited(with event: NSEvent) { owner?.hover(false) }
  private func drawFrame(_ image: NSImage, in rect: NSRect) {
    let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 4
    shadow.shadowOffset = NSSize(width: 0, height: -1)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.set()
    NSColor.white.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    let inset = rect.insetBy(dx: 3.5, dy: 3.5)
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: inset, xRadius: 5.5, yRadius: 5.5).addClip()
    NSColor(white: 0.94, alpha: 1).setFill()
    inset.fill()
    let scale = min(inset.width / image.size.width, inset.height / image.size.height)
    let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
    image.draw(
      in: NSRect(
        x: inset.midX - size.width / 2, y: inset.midY - size.height / 2, width: size.width,
        height: size.height), from: .zero, operation: .sourceOver, fraction: 1,
      respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
    NSGraphicsContext.restoreGraphicsState()
    NSColor.black.withAlphaComponent(0.14).setStroke()
    path.lineWidth = 0.5
    path.stroke()
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let owner, !owner.cards.isEmpty else { return }
    for i in (0..<min(3, owner.cards.count)).reversed() {
      let n = CGFloat(i)
      drawFrame(
        owner.cards[i].image, in: photo.insetBy(dx: n * 6, dy: 0).offsetBy(dx: 0, dy: n * 5))
    }
    guard owner.showControls else { return }
    NSColor(white: 0.97, alpha: 0.99).setFill()
    let circle = NSBezierPath(ovalIn: closeRect.insetBy(dx: 1, dy: 1))
    circle.fill()
    NSColor(white: 0, alpha: 0.18).setStroke()
    circle.lineWidth = 0.5
    circle.stroke()
    let cross = NSBezierPath()
    cross.lineWidth = 1.7
    cross.lineCapStyle = .round
    for sign in [-1.0, 1.0] {
      cross.move(to: NSPoint(x: closeRect.midX - 3.5, y: closeRect.midY - 3.5 * sign))
      cross.line(to: NSPoint(x: closeRect.midX + 3.5, y: closeRect.midY + 3.5 * sign))
    }
    NSColor(white: 0.18, alpha: 1).setStroke()
    cross.stroke()
    let options = optionsRect
    NSColor(white: 0.06, alpha: 0.72).setFill()
    NSBezierPath(roundedRect: options, xRadius: 11, yRadius: 11).fill()
    NSColor.white.setFill()
    for delta: CGFloat in [-5, 0, 5] {
      NSBezierPath(
        ovalIn: NSRect(x: options.maxX - 15.5 + delta, y: options.midY - 1.5, width: 3, height: 3)
      ).fill()
    }
    if owner.cards.count > 1 {
      let str = NSAttributedString(
        string: String(owner.cards.count),
        attributes: [
          .foregroundColor: NSColor.white,
          .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
        ])
      str.draw(
        at: NSPoint(
          x: options.minX + 11 - str.size().width / 2, y: options.midY - str.size().height / 2))
    }
  }
  override func menu(for event: NSEvent) -> NSMenu? { owner?.makeMenu() }
  override func mouseDown(with event: NSEvent) {
    press = nil
    let p = convert(event.locationInWindow, from: nil)
    if event.modifierFlags.contains(.control) {
      rightMouseDown(with: event)
      return
    }
    if owner?.showControls == true && closeRect.contains(p) {
      owner?.removeFront()
      return
    }
    if owner?.showControls == true && optionsRect.contains(p) {
      owner?.makeMenu().popUp(positioning: nil, at: p, in: self)
      return
    }
    if photo.contains(p) {
      press = event
      owner?.drag(true)
    }
  }
  override func mouseUp(with event: NSEvent) {
    guard press != nil else { return }
    press = nil
    if photo.contains(convert(event.locationInWindow, from: nil)) { owner?.preview() }
    owner?.drag(false)
  }
  override func mouseDragged(with event: NSEvent) {
    guard let origin = press, let owner, let card = owner.cards.first, let bytes = card.clip.png
    else { return }
    let delta = event.locationInWindow
    guard hypot(delta.x - origin.locationInWindow.x, delta.y - origin.locationInWindow.y) > 4 else {
      return
    }
    press = nil
    let writer: any NSPasteboardWriting
    do {
      writer = try ScreenshotDrag(bytes, when: card.clip.when)
    } catch {
      // Keep the image and file-promise paths available even on a full disk.
      writer = PNGPromise(bytes, when: card.clip.when)
      owner.onError?(tr(.dragFailed))
    }
    activeWriter = writer
    let item = NSDraggingItem(pasteboardWriter: writer)
    item.setDraggingFrame(photo, contents: card.image)
    beginDraggingSession(with: [item], event: origin, source: self)
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { .copy }
  func draggingSession(
    _ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation
  ) {
    (activeWriter as? ScreenshotDrag)?.finish(accepted: !operation.isEmpty)
    activeWriter = nil
    if !operation.isEmpty { owner?.removeFront() }
    owner?.drag(false)
  }
  override func swipe(with event: NSEvent) {
    if event.deltaX < 0 { owner?.removeFront() }
  }
}
