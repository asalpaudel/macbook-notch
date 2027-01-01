import SwiftUI
import Testing

@testable import Notch

struct VisualTests {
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
      let crop = CGRect(x: 0, y: view.bounds.height - 340, width: view.bounds.width, height: 340)
      let rep = try #require(view.bitmapImageRepForCachingDisplay(in: crop))
      view.cacheDisplay(in: crop, to: rep)
      try rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: out + "/" + name + ".png"))
    }
    try shot("idle")
    s.open()
    try shot("empty")
    store.player.track = Track(
      title: "Amber Skies", artist: "June Vale", playing: true, seconds: 92, total: 227,
      volume: 0.65, shuffle: false, art: "")
    try shot("music")
    s.musicExtra = .lyrics
    try shot("lyrics")
    s.musicExtra = nil
    s.close()
    s.compact = true
    try shot("compact")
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
    s.open(.today)
    try shot("today")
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
