import SwiftUI
import Testing

@testable import Notch

struct VisualTests {
  @MainActor @Test func menuBarMark() throws {
    let mark = StatusMark.image
    #expect(mark.isTemplate)
    #expect(mark.accessibilityDescription == "MacBook Notch")
    for scale in [1, 2] {
      let rep = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: 21 * scale,
          pixelsHigh: 17 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
      mark.draw(
        in: .init(x: 0, y: 0, width: rep.pixelsWide, height: rep.pixelsHigh), from: .zero,
        operation: .copy, fraction: 1)
      NSGraphicsContext.restoreGraphicsState()
      let holes = (2 * scale..<19 * scale).filter {
        (rep.colorAt(x: $0, y: 8 * scale)?.alphaComponent ?? 1) < 0.5
      }
      #expect(holes.count >= 5 * scale)
      #expect(holes.count <= 9 * scale)
      if let out = ProcessInfo.processInfo.environment["NOTCH_RENDER"] {
        try rep.representation(using: .png, properties: [:])!.write(
          to: URL(fileURLWithPath: out + "/mark-\(scale).png"))
      }
    }
  }

  @MainActor @Test func testRender() throws {
    guard let out = ProcessInfo.processInfo.environment["NOTCH_RENDER"] else { return }
    _ = NSApplication.shared
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let store = Store(folder: temp)
    let s = Session(store)
    let window = Panel()
    window.contentView = DropContainer(s)
    window.setFrame(CGRect(x: 0, y: 0, width: 510, height: 480), display: true)
    let view = window.contentView!
    func shot(_ name: String) throws {
      RunLoop.main.run(until: Date().addingTimeInterval(0.65))
      view.layoutSubtreeIfNeeded()
      view.displayIfNeeded()
      let height: CGFloat = name.hasPrefix("queue") || name.hasPrefix("lyrics") ? 436 : 340
      let crop = CGRect(
        x: 0, y: view.bounds.height - height, width: view.bounds.width, height: height)
      let rep = try #require(view.bitmapImageRepForCachingDisplay(in: crop))
      view.cacheDisplay(in: crop, to: rep)
      if name.hasPrefix("bar-"), let height = s.barHeight {
        let boundary = Int((height * CGFloat(rep.pixelsHigh) / crop.height).rounded())
        let center = rep.pixelsWide / 2
        #expect((rep.colorAt(x: center, y: boundary - 1)?.alphaComponent ?? 0) > 0.95)
        let spill = (0..<rep.pixelsWide).contains {
          (rep.colorAt(x: $0, y: boundary)?.alphaComponent ?? 1) > 0.01
        }
        #expect(!spill, "Unexpected pixels under the menu bar in \(name)")
      }
      try rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }
    try shot("idle")
    s.open()
    try shot("empty")
    store.player.track = Track(
      title: "Amber Skies", artist: "June Vale", playing: true, seconds: 92, total: 227,
      volume: 0.65, shuffle: false, art: "")
    store.player.source = .spotify
    try shot("music")
    store.player.loadQueue = { _, _ in
      [
        QueueTrack(
          title: "Last Light", artist: "April June", seconds: 192, musicID: "A1", playlistIndex: 1),
        QueueTrack(
          title: "Longitude", artist: "Juno, Lumen", seconds: 248, musicID: "A2", playlistIndex: 2),
        QueueTrack(
          title: "Everyone Who Ever Wandered Home (Extended Instrumental Version)",
          artist: "Mountain Studio Orchestra", seconds: 393, musicID: "A3", playlistIndex: 3),
        QueueTrack(title: "Coast", artist: "Echo", seconds: 123, musicID: "A4", playlistIndex: 4),
      ]
    }
    store.player.source = .music
    s.musicExtra = .queue
    try shot("queue")
    store.player.source = .spotify
    try shot("queue-hidden")
    store.player.spotifyLogin.configure("fixture")
    s.musicExtra = .queue
    try shot("queue-connect")
    s.musicExtra = .lyrics
    try shot("lyrics")
    store.player.lyrics = Lyric.parse(
      "[00:07]Sunday skies\n[01:30]The light changes\n[02:03]On the way home")
    try shot("lyrics-timed")
    s.musicExtra = nil
    s.close()
    s.compact = true
    try shot("compact")
    s.liveLyrics = true
    try shot("single-line")
    s.liveLyrics = false
    s.compact = false
    s.open(.shelf)
    try shot("shelf")
    s.open(.notes)
    try shot("notes")
    s.newNote("Send the deck to Mia before the call.\n●  Export the slides\n○  Add the cover image")
    store.data.notes[0].title = "Friday review"
    try shot("editor")
    s.dropping = true
    try shot("drop")
    s.dropping = false
    s.tools(.files)
    s.dropItems = [temp.appending(path: "Evening.png")]
    try shot("actions")
    s.open(.today)
    try shot("today")
    s.tools(.palette)
    try shot("palette")
    s.tools(.timers)
    try shot("timers")
    s.tools(.activities)
    try shot("activities")
    s.tools(.prompt)
    s.script =
      "A quiet space above your work.\nKeep your eyes on the camera as the text moves past."
    try shot("prompter")
    s.close()
    store.notice = Notice(
      title: "Mia Lee", text: "Can you send the slides before 10?", tab: .notes, sender: "Messages",
      isSample: true)
    try shot("notice")
    store.notice = nil
    s.open(.music)
    s.scale = 37.5 / 33
    window.setFrame(CGRect(x: 0, y: 0, width: 510 * s.scale, height: 480 * s.scale), display: true)
    try shot("scaled")
    s.open(.notes)
    try shot("scaled-editor")
    s.close()
    for (camera, top, bar) in [
      (208.0, 37.5, 38.0), (0, 0, 22), (0, 0, 24), (220, 32, 32), (248, 37.5, 38), (0, 0, 28),
    ] {
      s.scale = Geometry(.zero, cameraWidth: camera, top: top).scale
      s.barHeight = bar
      window.setFrame(
        CGRect(x: 0, y: 0, width: ceil(510 * s.scale), height: ceil(480 * s.scale)), display: true)
      try shot("bar-\(Int(camera))-\(Int(bar))")
    }
    s.scale = 37.5 / 33
    s.barHeight = 38
    window.setFrame(CGRect(x: 0, y: 0, width: 580, height: 546), display: true)
    s.levelKeys.show(.init(kind: .volume, value: 0.625))
    try shot("bar-volume")
    s.levelKeys.show(.init(kind: .volume, value: 0.625, muted: true))
    try shot("bar-muted")
    s.levelKeys.show(.init(kind: .brightness, value: 1))
    try shot("bar-brightness")
    s.open(.music)
    s.levelKeys.show(.init(kind: .brightness, value: 0.375))
    try shot("brightness-open")
    s.close()
    s.levelKeys.clear()
    store.hud = .charge(82, true)
    try shot("bar-charging")
    store.hud = nil
    store.data.timers = [Countdown(name: "Short break", end: Date().addingTimeInterval(90))]
    try shot("bar-timer")
    store.data.timers = nil
    s.compact = true
    try shot("bar-minimal")
    store.player.track = nil
    try shot("bar-idle")
    for page in [PreferencePage.general, .appearance, .privacy] {
      let preferences = NSHostingView(
        rootView: SettingsView(session: s, reposition: {}, refreshShortcut: {}, page: page))
      window.contentView = preferences
      window.setFrame(CGRect(x: 0, y: 0, width: 754, height: 592), display: true)
      RunLoop.main.run(until: Date().addingTimeInterval(0.6))
      preferences.layoutSubtreeIfNeeded()
      let image = try #require(preferences.bitmapImageRepForCachingDisplay(in: preferences.bounds))
      preferences.cacheDisplay(in: preferences.bounds, to: image)
      try image.representation(using: .png, properties: [:])!.write(
        to: URL(
          fileURLWithPath: out
            + (page == .general ? "/settings.png" : "/settings-\(page.rawValue).png")))
    }
  }
}

struct EditingTests {
  @MainActor @Test func editUnicodeChecklist() {
    _ = NSApplication.shared
    let editor = MarkdownText()
    var updated = ""
    editor.changed = { updated = $0 }
    editor.string = "Review 🎵"
    editor.setSelectedRange(NSRange(location: 7, length: 2))
    editor.wrap("**")
    #expect(updated == "Review **🎵**")
    editor.checklist()
    #expect(updated == "Review **🎵**\n○  ")
  }
  @MainActor @Test func captureFiles() throws {
    let temp = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let store = Store(folder: temp)
    let pasteboard = NSPasteboard.withUniqueName()
    defer {
      pasteboard.releaseGlobally()
      try? FileManager.default.removeItem(at: temp)
    }
    let original = temp.appending(path: "File.txt")
    try Data("Hello".utf8).write(to: original)
    pasteboard.writeObjects([original as NSURL])
    #expect(store.capture(pasteboard) == [original])
    pasteboard.clearContents()
    pasteboard.setString("New excerpt", forType: .string)
    let captured = try #require(store.capture(pasteboard).first)
    #expect(try String(contentsOf: captured, encoding: .utf8) == "New excerpt")
  }
}
