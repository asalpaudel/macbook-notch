import Foundation
import Testing

@testable import Notch

struct LyricsTests {
  private let track = Track(
    title: "Day & Night", artist: "A + B", playing: true, seconds: 42,
    total: 180, volume: 0.25, shuffle: true, art: "fixture")

  @Test func optInOnlyForSpotify() {
    #expect(MusicLookup.shouldSync(enabled: true, source: .spotify, track: track))
    #expect(!MusicLookup.shouldSync(enabled: false, source: .spotify, track: track))
    for source: Source? in [.safari, .chrome, .music, nil] {
      #expect(!MusicLookup.shouldSync(enabled: true, source: source, track: track))
    }
    var live = track
    live.total = 0
    #expect(!MusicLookup.shouldSync(enabled: true, source: .spotify, track: live))
  }

  @Test func requestContainsOnlySongMetadata() throws {
    let request = try MusicLookup.request(track)
    let url = try #require(request.url)
    #expect(url.host == "lrclib.net")
    #expect(url.scheme == "https")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    #expect(
      items == [
        URLQueryItem(name: "track_name", value: track.title),
        URLQueryItem(name: "artist_name", value: track.artist),
      ])
  }

  @Test func scheduleFollowsPausesAndSeeks() {
    let lines = Lyric.parse("[00:01]A\n[00:12]B\n[00:17]C")
    let now = Date()
    #expect(Lyric.changes(lines, position: 10, playing: false, now: now) == [now])
    let upcoming = Lyric.changes(lines, position: 12, playing: true, now: now)
    #expect(upcoming.count == 2)
    #expect(abs(upcoming[1].timeIntervalSince(now) - 5.01) < 0.001)
    #expect(Lyric.changes(lines, position: 0, playing: true, now: now).count == 4)
  }

  @Test func skipsMalformedAndDifferentVersions() throws {
    let results = Data(
      """
      [{"duration":180,"syncedLyrics":"plain"},
       {"duration":176,"syncedLyrics":"[00:01]Other"},
       {"duration":181,"syncedLyrics":"[00:05]First"},
       {"duration":180,"syncedLyrics":null}]
      """.utf8)
    #expect(try MusicLookup.timedLines(results, duration: 180) == [Lyric(time: 5, text: "First")])
    #expect(try MusicLookup.timedLines(results, duration: 300).isEmpty)
  }
}
