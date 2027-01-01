import SwiftUI

enum MusicExtra: String {
  case lyrics = "Lyrics"
  case queue = "Up next"
}

struct MusicSettings: View {
  let player: Player
  @Bindable var session: Session
  @AppStorage("browserDetection") var browser = false
  @AppStorage("spotifyTimedLyrics") private var automaticLyrics = false
  @AppStorage("spectrum") var capture = false
  var body: some View {

    Section("Music") {
      if #available(macOS 14.2, *) {
        Toggle("Use live system audio for the waveform", isOn: $capture)
        if let problem = player.spectrum.problem { Text(problem).font(.caption) }
      }
      Toggle("Include Safari and Chrome in Automatic", isOn: $browser)
      Text("Checks media in the active tab. Requires JavaScript from Apple Events in each browser.")
        .font(.caption).foregroundStyle(.secondary)
    }
    Section("Lyrics") {
      Toggle("Show a lyric below the compact notch", isOn: $session.liveLyrics)
      Toggle("Auto-sync lyrics for Spotify", isOn: $automaticLyrics)
      Text(
        "Auto-sync sends title and artist to LRCLIB when Lyrics is open or the compact lyric is enabled during playback. Leave auto-sync off to use local .lrc files."
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    SpotifySettings(login: player.spotifyLogin, advanced: false)
  }
}

struct Lyric: Equatable {
  let time: Double
  let text: String
  static func changes(_ lines: [Lyric], position: Double, playing: Bool, now: Date) -> [Date] {
    guard playing else { return [now] }
    return [now]
      + lines.compactMap { line in
        guard line.time > position else { return nil }
        return now.addingTimeInterval(line.time - position + 0.01)
      }
  }

  static func parse(_ source: String) -> [Lyric] {
    source.components(separatedBy: .newlines).flatMap { line -> [Lyric] in
      let parts = line.components(separatedBy: "]")
      guard let text = parts.last?.trimmingCharacters(in: .whitespaces), !text.isEmpty else {
        return []
      }
      return parts.dropLast().compactMap { tag in
        let fields = tag.dropFirst().split(separator: ":")
        guard tag.first == "[", fields.count == 2, let m = Double(fields[0]),
          let s = Double(fields[1]), m >= 0, s >= 0, s < 60, m < 1e6
        else { return nil }
        return Lyric(time: m * 60 + s, text: text)
      }
    }.sorted { $0.time < $1.time }
  }
}
enum MusicLookup {
  private struct Match: Decodable {
    let syncedLyrics: String?
    let duration: Double?
  }

  static func shouldSync(enabled: Bool, source: Source?, track: Track) -> Bool {
    enabled && source == .spotify && track.total > 0 && !track.artist.isEmpty
      && !track.title.isEmpty
  }

  static func request(_ track: Track) throws -> URLRequest {
    var url = URLComponents(string: "https://lrclib.net/api/search")!
    url.queryItems = [
      .init(name: "track_name", value: track.title),
      .init(name: "artist_name", value: track.artist),
    ]
    url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    guard let target = url.url else { throw URLError(.badURL) }
    var request = URLRequest(url: target)
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    request.setValue(
      "MacBook Notch/" + version + " (https://github.com/asalpaudel/macbook-notch)",
      forHTTPHeaderField: "User-Agent")
    return request
  }

  static func timedLines(_ data: Data, duration: Double) throws -> [Lyric] {
    let matches = try JSONDecoder().decode([Match].self, from: data)
    func difference(_ item: Match) -> Double {
      item.duration.map { abs($0 - duration) } ?? .infinity
    }
    for match in matches.sorted(by: { difference($0) < difference($1) }) {
      guard let text = match.syncedLyrics,
        duration <= 0 || match.duration == nil || difference(match) <= 5
      else { continue }
      let lines = Lyric.parse(text)
      if !lines.isEmpty { return lines }
    }
    return []
  }

  private static let session = MusicHTTP.session()
  static func lyrics(_ track: Track) async throws -> [Lyric] {
    let (data, response) = try await session.data(for: request(track))
    try Task.checkCancellation()
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw OperationFailure("Lyrics unavailable.")
    }
    return try timedLines(data, duration: track.total)
  }
}

struct LyricsView: View {
  let session: Session
  let track: Track
  var lyrics: [Lyric] { player.lyrics }
  @State private var message = "Send title and artist to LRCLIB to find timed lyrics."
  @AppStorage("spotifyTimedLyrics") private var automaticLyrics = false
  @State private var lookup = false
  @State private var attempts = 0
  private var automatic: Bool {
    MusicLookup.shouldSync(enabled: automaticLyrics, source: player.source, track: track)
  }
  var player: Player { session.store.player }
  var body: some View {
    VStack(spacing: 6) {
      Divider()
      if lyrics.isEmpty {
        line(message, 12, .medium, .ash)
        HStack {
          chip(lookup ? "Searching…" : "Find lyrics", 116, player.tint) { attempts += 1 }
            .disabled(lookup)
          chip("Import .lrc", 112, .sky) {
            session.choose { urls in
              guard let url = urls.first,
                let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                size < 1_000_000, let data = try? String(contentsOf: url, encoding: .utf8)
              else {
                message = "Choose a UTF-8 .lrc file under 1 MB."
                return
              }
              guard player.track?.key == track.key else { return }
              player.lyrics = Lyric.parse(data)
              message = "No timed lines in this file."
            }
          }.disabled(lookup)
        }
      } else {
        let changes = Lyric.changes(
          lyrics, position: player.position, playing: track.playing, now: .now)
        TimelineView(.explicit(changes)) { _ in
          let position = player.position
          let index = lyrics.lastIndex { $0.time <= position } ?? -1
          VStack(spacing: 0) {
            ForEach(max(0, index - 1)..<min(lyrics.count, max(index + 2, 3)), id: \.self) { i in
              Button {
                player.refresh(.seek(lyrics[i].time))
              } label: {
                line(
                  lyrics[i].text, i == index ? 15 : 12, .semibold, i == index ? player.tint : .ash
                ).frame(width: 400, height: 28)
              }
            }
          }
        }
      }
    }
    .task(id: automatic) {
      if automatic { await search() }
    }
    .task(id: attempts) {
      if attempts > 0 { await search() }
    }
  }

  private func search() async {
    guard lyrics.isEmpty, !lookup else { return }
    let source = player.source
    lookup = true
    defer { lookup = false }
    do {
      try await Task.sleep(for: .milliseconds(350))
      guard player.track?.key == track.key, source == player.source, lyrics.isEmpty else { return }
      let found = try await MusicLookup.lyrics(track)
      guard player.track?.key == track.key, source == player.source, !Task.isCancelled,
        lyrics.isEmpty
      else { return }
      player.lyrics = found
      message = "No synced lyrics found. Try a local .lrc file."
    } catch {
      if !Task.isCancelled { message = "LRCLIB unavailable. Retry or import a local .lrc file." }
    }
  }
}
