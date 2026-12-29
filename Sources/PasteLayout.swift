import AppKit
import Carbon.HIToolbox

@MainActor enum PasteLayout {
  // Inspect the active layout including the command layer (e.g. Dvorak–QWERTY).
  // If we cannot identify V we leave the content on the pasteboard.
  static func key(for flags: CGEventFlags) -> CGKeyCode? {
    key(
      for: flags, current: TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      fallback: TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue())
  }
  static func key(
    for flags: CGEventFlags, current: TISInputSource?, fallback: @autoclosure () -> TISInputSource?
  ) -> CGKeyCode? {
    // The physical ANSI V key can be a different command on a remapped layout.
    lookup(current, flags) ?? lookup(fallback(), flags)
  }
  private static func lookup(_ source: TISInputSource?, _ flags: CGEventFlags) -> CGKeyCode? {
    guard let current = source,
      let pointer = TISGetInputSourceProperty(current, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
    guard let bytes = CFDataGetBytePtr(data) else { return nil }
    return withExtendedLifetime(current) {
      let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
      let modifiers: UInt32 = flags.contains(.maskCommand) ? UInt32(cmdKey) >> 8 : 0
      let keyboard = UInt32(LMGetKbdType())
      for key in UInt16(0)...UInt16(50) {
        var state: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
          layout, key, UInt16(kUCKeyActionDown), modifiers, keyboard,
          UInt32(kUCKeyTranslateNoDeadKeysMask), &state, 4, &length, &chars)
        if status == noErr && length == 1 && (chars[0] == 118 || chars[0] == 86) { return key }
      }
      return nil
    }
  }
}
