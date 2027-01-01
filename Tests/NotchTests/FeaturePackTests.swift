import SwiftUI
import Testing

@testable import Notch

struct FeaturePackTests {
  @Test func conversionUnits() {
    #expect(Conversion.evaluate("1 km to m") == "1000 m")
    #expect(Conversion.evaluate("32°F in C")?.hasPrefix("0 ") == true)
    #expect(Conversion.evaluate("2h → min")?.hasPrefix("120 ") == true)
    #expect(Conversion.evaluate("-40 C to F")?.hasPrefix("-40 ") == true)
    #expect(Conversion.evaluate("4 kg to km") == nil)
    #expect(Conversion.evaluate("nan m to ft") == nil)
    #expect(Conversion.evaluate("9GB to MB")?.hasPrefix("9000 ") == true)
  }

  @MainActor @Test func clipboardSearch() {
    let image = Clip(
      image: NSImage(size: .init(width: 1, height: 1)), recognized: "Café prices", pinned: true)
    #expect(ClipFilter.images.includes(image, query: "price cafe", pinned: true))
    #expect(!ClipFilter.text.includes(image, query: "", pinned: false))
    let link = Clip(text: "https://example.org/Guide")
    #expect(ClipFilter.links.includes(link, query: "guide org", pinned: false))
    #expect(!ClipFilter.links.includes(link, query: "", pinned: true))
    #expect(!ClipFilter.text.includes(link, query: "", pinned: false))
    #expect(!Clip(text: "https://example.org text").isLink)
  }

  @MainActor @Test func sleepFiresOnce() {
    let sleep = MusicSleep()
    let start = Date()
    var pauses = 0
    sleep.schedule(minutes: 1, now: start) { pauses += 10 }
    sleep.schedule(minutes: 2, now: start) { pauses += 1 }
    sleep.expire(start.addingTimeInterval(119))
    #expect(pauses == 0)
    sleep.expire(start.addingTimeInterval(120))
    sleep.expire(start.addingTimeInterval(240))
    #expect(pauses == 1 && sleep.end == nil)
    sleep.schedule(minutes: 1, now: start) { pauses += 1 }
    sleep.cancel()
    sleep.expire(start.addingTimeInterval(240))
    #expect(pauses == 1)
  }

  @Test func sleepNeverResumesPlayback() {
    for source in Source.allCases {
      #expect(Playback.pause.command(for: source) == (source.browser ? "v.pause()" : "a.pause()"))
    }
  }

  @Test func recordingClockExcludesPauses() {
    var time = RecordingTime()
    time.resume(1)
    time.resume(3)
    time.pause(6)
    time.pause(8)
    #expect(time.elapsed(42) == 5)
    time.resume(43)
    #expect(time.elapsed(60) == 22)
  }
  @Test func idleCadenceUsesElapsedTime() {
    var timer = Cadence()
    let checks = [
      timer.due(30, at: 0), timer.due(30, at: 25), timer.due(30, at: 31),
      timer.due(5, at: 36), timer.due(5, at: 36),
    ]
    #expect(checks == [true, false, true, true, false])
  }
  @Test func resourceSample() throws {
    let sample = try #require(ProcessSample.read())
    #expect(sample.memory > 0)
    #expect(sample.usage(since: sample) == 0)
    let next = ProcessSample(time: sample.time + 2, cpu: sample.cpu + 0.5, memory: sample.memory)
    #expect(abs(next.usage(since: sample) - 25) < 0.01)
    #expect(CGEventType(rawValue: UInt32.max) != nil)
  }
  @Test func animationBounds() throws {
    for style in MotionPreset.allCases {
      #expect((0.6...1.8).contains(style.values.speed))
      #expect((0...0.35).contains(style.values.bounce))
    }
    var look = Appearance()
    look.accent = .wallpaper
    let data = try JSONEncoder().encode(look)
    #expect(try JSONDecoder().decode(Appearance.self, from: data) == look)
  }

  @MainActor @Test func compactLineDefersToOtherContent() {
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let store = Store(folder: temp)
    let session = Session(store)
    let original = session.liveLyrics
    defer { session.liveLyrics = original }
    session.rules = ["app": "Minimal", "other": "unrecognized"]
    #expect(session.rule(for: "app") == .quiet)
    #expect(session.rule(for: "other") == .normal)
    session.barHeight = 38
    session.liveLyrics = true
    store.player.track = Track(
      title: "Demo", artist: "Example", playing: true, seconds: 0, total: 120, volume: 0.5,
      shuffle: false, art: "")
    #expect(session.size.height == 38)
    store.player.lyrics = Lyric.parse("[00:00]Sample")
    #expect(session.size.height == 66 && !session.inMenuBar)
    session.suspended = true
    #expect(!session.canShowLine)
    session.suspended = false
    session.quiet = true
    #expect(session.size.height == 38 && !session.showsWave)
    session.quiet = false
    store.hud = .charge(50, true)
    #expect(!session.showLine)
    session.open(.music)
    #expect(!session.showLine)
  }

  @Test func dropTargets() {
    #expect(DropTarget(x: -87) == .actions)
    #expect(DropTarget(x: -86) == .shelf)
    #expect(DropTarget(x: 86) == .shelf)
    #expect(DropTarget(x: 87) == .share)
  }
  @MainActor @Test func batchStopsAtConflict() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = Store(folder: root)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appending(path: "output")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let inputs = ["one", "two", "three"].map { root.appending(path: $0) }
    for url in inputs { try Data("demo".utf8).write(to: url) }
    try Data("keep".utf8).write(to: folder.appending(path: "two"))
    store.jobs.runBatch(inputs.map { .copy($0, folder) }, store: store)
    for _ in 0..<100 where store.jobs.current != nil {
      try await Task.sleep(for: .milliseconds(25))
    }
    #expect(store.jobs.current == nil)
    #expect(try Data(contentsOf: folder.appending(path: "one")) == Data("demo".utf8))
    #expect(try Data(contentsOf: folder.appending(path: "two")) == Data("keep".utf8))
    #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "three").path))
  }
}
