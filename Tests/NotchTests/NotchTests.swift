import SwiftUI
import Testing

@testable import Notch

struct NotchTests {
  @Test func testHoverAndExit() {
    var h = HoverState()
    func step(_ t: Double, _ inside: Bool, _ opened: Bool = false, _ held: Bool = false)
      -> HoverState.Action
    {
      h.sample(time: t, inside: inside, opened: opened, delay: 0.2, keep: held)
    }
    #expect(step(1, true) == .none)
    #expect(step(1.1, false) == .none)
    #expect(step(1.4, true) == .none)
    #expect(step(1.61, true) == .open)
    #expect(step(2, false, true) == .none)
    #expect(step(2.3, true, true) == .none)
    #expect(step(3, false, true, true) == .none)
    #expect(step(4, false, true) == .none)
    #expect(step(4.5, false, true) == .close)
    h.requireExit = true
    #expect(step(5, true) == .none)
    #expect(step(7, true) == .none)
  }
  @Test func testLayout() {
    for (w, h) in [(0.0, 0.0), (184, 33), (208, 37.5)] {
      let g = Geometry(CGRect(x: -1710, y: 300, width: 1710, height: 1112), cameraWidth: w, top: h)
      let r = g.rect(CGSize(width: 184, height: 33))
      #expect(r.width >= w)
      #expect(r.height >= h)
      #expect(r.midX == -855)
      #expect(r.maxY == 1412)
    }
  }
  @Test func testStorage() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(folder: folder)
    let url = folder.appending(path: "document.txt")
    try "original".write(to: url, atomically: true, encoding: .utf8)
    store.data.notes.append(Note(title: "Hi", body: "one 🐦", pinned: true))
    store.data.add([url, url])
    store.data.tasks.append(Todo(text: "test"))
    store.flush()
    let copy = Store(folder: folder)
    #expect(copy.data.notes.first?.body == "one 🐦")
    #expect(copy.data.shelf.count == 1)
    #expect(copy.data.tasks.first?.text == "test")
    copy.data.shelf[0].pinned = true
    copy.data.prune(.distantFuture, hours: 1)
    #expect(copy.data.shelf.count == 1)
    copy.data.shelf[0].pinned = false
    copy.data.prune(.distantFuture, hours: 1)
    #expect(copy.data.shelf.isEmpty)
    #expect(try String(contentsOf: url, encoding: .utf8) == "original")
  }
  @Test func testTimer() {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(folder: folder)
    store.toggleTimer(minutes: 2)
    #expect(store.data.remaining(Date()) == 120)
    store.toggleTimer(minutes: 2)
    #expect(store.data.remaining(.distantFuture) == 120)
    store.toggleTimer(minutes: 2)
    store.tick(.distantFuture)
    #expect(!store.activeTimer)
    store.flush()
  }
  @Test func testSurfacePriority() {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let s = Session(Store(folder: folder))
    s.open(.notes)
    s.store.notice = Notice(title: "Test", text: "Hi", tab: .today)
    #expect(s.surface == .tab(.notes))
    #expect(s.size.height == 298)
    s.dropping = true
    #expect(s.surface == .drop)
    s.close()
    #expect(s.surface == .alert)
    s.hideMessage = true
    #expect(s.size.height == 96)
  }
}
struct BannerTests {
  @Test func testAllowList() {
    #expect(Banner.parse(["Mail", "Sensitive", "Body"], allowed: [.messages]) == nil)
    #expect(Banner.parse(["Messages", "Mia Lee", "Howdy"], allowed: []) == nil)
    #expect(
      Banner.parse(["Messages", "now", "Mia Lee", "Howdy"], allowed: [.messages])?.body == "Howdy")
  }
}

struct RecoveryTests {
  @Test func damagedFileIsPreserved() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "library.json")
    let bytes = Data("invalid-json".utf8)
    try bytes.write(to: file)
    let store = Store(folder: folder)
    #expect(store.saveError)
    store.data.notes.append(Note(title: "New note"))
    store.flush()
    #expect(try Data(contentsOf: file) == bytes)
  }

  @Test func compactAndExpandedSizes() {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = Session(Store(folder: folder))
    #expect(session.size == CGSize(width: 184, height: 33))
    session.open(.music)
    #expect(session.size == CGSize(width: 460, height: 182))
    session.store.player.track = Track(
      title: "Track", artist: "Performer", playing: true, seconds: 1, total: 180, volume: 0.5,
      shuffle: false, art: "")
    #expect(session.size == CGSize(width: 460, height: 231))
    session.close()
    #expect(session.size == CGSize(width: 256, height: 35))
    session.newNote()
    #expect(session.size == CGSize(width: 460, height: 253))
    session.dropping = true
    #expect(session.size == CGSize(width: 460, height: 204))
    session.close()
  }
}
