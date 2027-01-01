import SwiftUI

enum MusicExtra: String {
  case lyrics = "Lyrics"
  case queue = "Up next"
}

struct MusicSettings: View {
  let player: Player
  @AppStorage("browserDetection") var browser = false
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
    SpotifySettings(login: player.spotifyLogin, advanced: false)
  }
}

struct Lyric: Equatable {
  let time: Double
  let text: String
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
  static func fetch(_ req: URLRequest) async throws -> Data {
    let (data, response) = try await URLSession.shared.data(for: req)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw OperationFailure("Unavailable. Check access or try again.")
    }
    return data
  }
  static func lyrics(_ track: Track) async throws -> [Lyric] {
    var url = URLComponents(string: "https://lrclib.net/api/search")!
    url.queryItems = [
      .init(name: "track_name", value: track.title),
      .init(name: "artist_name", value: track.artist),
    ]
    guard let target = url.url else { return [] }
    var req = URLRequest(url: target)
    req.setValue("MacBook Notch/0.1.0", forHTTPHeaderField: "User-Agent")
    struct Match: Decodable {
      let syncedLyrics: String?
      let duration: Double?
    }
    let matches = try JSONDecoder().decode([Match].self, from: try await fetch(req))
    let best = matches.filter { $0.syncedLyrics != nil }.min {
      abs(($0.duration ?? 0) - track.total) < abs(($1.duration ?? 0) - track.total)
    }
    return Lyric.parse(best?.syncedLyrics ?? "")
  }
}
struct LyricsView: View {
  let session: Session
  let track: Track
  var lyrics: [Lyric] { player.lyrics }
  @State private var message = "Send title and artist to LRCLIB to find timed lyrics."
  @State private var lookup = false
  var player: Player { session.store.player }
  var body: some View {
    VStack(spacing: 6) {
      Divider()
      if lyrics.isEmpty {
        line(message, 12, .medium, .ash)
        HStack {
          chip(lookup ? "Searching…" : "Find lyrics", 116, player.tint) { lookup = true }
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
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
          let index = lyrics.lastIndex { $0.time <= player.position } ?? -1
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
    }.task(id: lookup) {
      guard lookup else { return }
      do {
        defer { lookup = false }
        let found = try await MusicLookup.lyrics(track)
        guard player.track?.key == track.key, !Task.isCancelled else { return }
        player.lyrics = found
        message = "No synced lyrics found. Try a local .lrc file."
      } catch { message = error.localizedDescription }
    }
  }
}
