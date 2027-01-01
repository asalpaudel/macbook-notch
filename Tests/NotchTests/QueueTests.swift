import Foundation
import Testing

@testable import Notch

struct QueueTests {
  @Test func visibilityFollowsSourceAndConfiguration() {
    #expect(PlaybackQueue.source(.spotify, configured: false) == nil)
    #expect(PlaybackQueue.source(.spotify, configured: true) == .spotify)
    #expect(PlaybackQueue.source(.music, configured: false) == .music)
    for source: Source? in [nil, .chrome, .safari] {
      #expect(PlaybackQueue.source(source, configured: true) == nil)
    }
  }

  @Test func spotifyDetails() throws {
    let data = Data(
      """
      {"queue":[
        {"name":"Turning · Point","artists":[{"name":"Vela"},{"name":"Nova"}],
         "duration_ms":192878,"album":{"images":[
           {"url":"https://i.scdn.co/large","width":640},
           {"url":"https://i.scdn.co/small","width":64},
           {"url":"https://i.scdn.co.invalid/cover","width":12}]}},
        null, {"name":null},
        {"name":"Episode","show":{"name":"In conversation"},"images":[{"url":"file:///ignored"}]},
        {"name":"Encore"},{"name":"Encore"}
      ]}
      """.utf8)
    let tracks = try PlaybackQueue.spotify(data)
    #expect(tracks.count == 4)
    #expect(tracks[0].title == "Turning · Point")
    #expect(tracks[0].artist == "Vela, Nova")
    #expect(tracks[0].artwork?.absoluteString == "https://i.scdn.co/small")
    #expect(tracks[0].seconds == 192)
    #expect(tracks[1].artist == "In conversation")
    #expect(tracks[1].artwork == nil)
    #expect(tracks[2] == tracks[3])
    #expect(try PlaybackQueue.spotify(Data("{\"queue\":[]}".utf8)).isEmpty)
  }

  @MainActor @Test func unavailableQueueDoesNotExpandPanel() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(folder: root)
    let session = Session(store)
    session.open(.music)
    store.player.track = Track(
      title: "Arc", artist: "May", playing: true, seconds: 1, total: 200, volume: 0.3,
      shuffle: false, art: "")
    store.player.source = .music
    session.musicExtra = .queue
    #expect(session.size.height == 398)
    session.barHeight = 38
    session.look.height = 50
    store.notice = Notice(title: "Sample", text: "Test", tab: .music)
    #expect(session.size.height <= 480)
    store.notice = nil
    session.barHeight = nil
    store.player.source = .spotify
    #expect(session.visibleMusicExtra == nil)
    #expect(session.size.height == 231)
    session.musicExtra = .lyrics
    #expect(session.size.height == 342)
  }

  @Test func noAccessWithoutToken() async {
    await #expect(throws: OperationFailure.self) {
      try await PlaybackQueue.load(.spotify, token: "")
    }
  }
}

extension QueueTests {
  @Test func directPlaybackUsesClickedItemAndNoTitleInterpolation() throws {
    let payload = Data(
      """
      {"queue":[
        {"name":"Same","uri":"spotify:track:0000000000000000000001"},
        {"name":"Same","uri":"spotify:track:0000000000000000000002"},
        {"name":"Missing"},
        {"name":"Restricted","uri":"spotify:track:0000000000000000000003","is_playable":false},
        {"name":"Local","uri":"spotify:local:artist:title:duration"},
        {"name":"Invalid","uri":"spotify:track:A;bad"},
        {"name":"Podcast","uri":"spotify:episode:0000000000000000000004"}]}
      """.utf8)
    let items = try PlaybackQueue.spotify(payload)
    let second = try #require(items[1].selection(for: .spotify))
    #expect(second != items[0].selection(for: .spotify))
    #expect(items[1].selection(for: .music) == nil)
    for index in 2...5 { #expect(items[index].selection(for: .spotify) == nil) }
    #expect(items[6].selection(for: .spotify) != nil)
    try second.play { script, data in
      #expect(script.contains("a.playTrack(target)"))
      #expect(!script.contains("Same"))
      #expect(!script.contains("spotify:track:"))
      #expect(!script.contains("nextTrack"))
      let uri = data.flatMap { try? JSONDecoder().decode(String.self, from: $0) }
      #expect(uri == "spotify:track:0000000000000000000002")
      return Data()
    }
    #expect(throws: OperationFailure.self) { try second.play { _, _ in nil } }
  }

  @Test func playlistRowsCheckPersistentIdentity() throws {
    let item = QueueTrack(
      title: "Test", artist: "Band", seconds: 123, musicID: "A43F", playlistIndex: 13)
    let target = try #require(item.selection(for: .music))
    #expect(item.selection(for: .spotify) == nil)
    #expect(item.selection(for: .safari) == nil)
    #expect(target == .music(id: "A43F", index: 13))
    try target.play { script, data in
      #expect(script.contains("t.persistentID() !== target.id"))
      #expect(script.contains("a.play(t)"))
      #expect(data != nil)
      return Data()
    }
  }
}
