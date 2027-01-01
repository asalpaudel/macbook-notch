import AppKit
import Testing

@testable import Notch

struct LevelTests {
  private let reading = LevelReading(kind: .volume, value: 0.5)

  private func press(
    _ key: LevelKey, up: Bool = false, repeatKey: Bool = false,
    flags: NSEvent.ModifierFlags = []
  ) -> LevelPress {
    let data = key.rawValue << 16 | (up ? 0xb00 : 0xa00) | (repeatKey ? 1 : 0)
    return LevelPress(subtype: 8, data: data, modifiers: flags)!
  }

  @Test func ignoresUnrelatedMediaEvents() {
    for code in [4, 5, 6, 12, 16, 17, 18, 19, 20, 21] {
      #expect(LevelPress(subtype: 8, data: code << 16 | 0xa00, modifiers: []) == nil)
    }
    #expect(LevelPress(subtype: 7, data: 0xa00, modifiers: []) == nil)
    #expect(LevelPress(subtype: 8, data: 0, modifiers: []) == nil)
  }

  @Test func consumedDownOwnsRepeatAndRelease() {
    for key in LevelKey.allCases {
      var router = LevelRouter()
      var writes = 0
      func apply() -> LevelReading? {
        writes += 1
        return reading
      }
      let down = router.route(press(key), now: 1, adjust: apply)
      let hold = router.route(press(key, repeatKey: true), now: 1.1, adjust: apply)
      let up = router.route(press(key, up: true), now: 1.2, adjust: apply)
      #expect(down == .show(reading))
      #expect(hold == (key == .mute ? .consume : .show(reading)))
      #expect(up == .consume)
      #expect(writes == (key == .mute ? 1 : 2))
    }
  }

  @Test func failedWriteLetsSystemHandleEntireBurst() {
    var router = LevelRouter()
    var writes = 0
    let failure = router.route(press(.brightnessDown), now: 2) { nil }
    #expect(failure == .system)
    for input in [
      press(.brightnessDown, repeatKey: true), press(.brightnessDown, up: true),
      press(.volumeUp), press(.volumeUp, up: true),
    ] {
      let route = router.route(input, now: 2.1) {
        writes += 1
        return reading
      }
      #expect(route == .system)
    }
    #expect(writes == 0)
    let next = router.route(press(.volumeUp), now: 4.1) { reading }
    #expect(next == .show(reading))
  }

  @Test func unsupportedShortcutsNeverWrite() {
    for flags: NSEvent.ModifierFlags in [
      .command, .option, .control, .shift, [.command, .option, .shift],
    ] {
      var router = LevelRouter()
      let route = router.route(press(.volumeUp, flags: flags), now: 1) {
        Issue.record("Unexpected adjustment")
        return reading
      }
      #expect(route == .system)
    }
    let fine = press(.brightnessUp, flags: [.option, .shift, .function])
    #expect(fine.fine && !fine.shortcut)
    #expect(!press(.volumeUp, flags: [.capsLock, .function]).shortcut)
  }

  @Test func boundedStepsAndMute() {
    for key in [LevelKey.brightnessUp, .volumeUp] {
      #expect(key.next(0.5, fine: false) == 0.5625)
      #expect(key.next(0.5, fine: true) == 0.515625)
      #expect(key.next(0.99, fine: false) == 1)
    }
    for key in [LevelKey.brightnessDown, .volumeDown] {
      #expect(key.next(0.5, fine: false) == 0.4375)
      #expect(key.next(0.5, fine: true) == 0.484375)
      #expect(key.next(0.01, fine: false) == 0)
    }
    #expect(LevelReading(kind: .volume, value: 0.6, muted: true).percent == 0)
    #expect(LevelReading(kind: .brightness, value: 0.625).percent == 63)
  }

  @MainActor @Test func preservesOpenEditorAndRestoresCompactState() {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = Session(Store(folder: root))
    session.newNote("Sample")
    let selection = session.noteID
    let size = session.size
    session.levelKeys.show(reading)
    #expect(session.size == size)
    #expect(session.noteID == selection && session.editing && session.surface == .tab(.notes))
    session.close()
    #expect(session.inMenuBar && session.size.width >= 372)
    session.levelKeys.configure(false)
    #expect(session.levelKeys.reading == nil)
    #expect(session.size.width < 372)
  }
}
