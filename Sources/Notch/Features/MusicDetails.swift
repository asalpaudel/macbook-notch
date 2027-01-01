import SwiftUI

enum MusicExtra: String, CaseIterable {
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
    SpotifySettings(login: player.spotifyLogin)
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
  static func queue(_ source: Source?, token: String) async throws -> [String] {
    if source == .music {
      let js = """
        const a=Application('com.apple.Music');if(!a.running())throw Error();
        const p=a.currentPlaylist.tracks, start=a.currentTrack.index(), rows=[];
        for(let i=start;i<Math.min(start+12,p.length);i++) rows.push(p[i].name()+' · '+p[i].artist());
        JSON.stringify(rows)
        """
      guard let data = MediaBridge.run(js) else { throw OperationFailure("No playlist available.") }
      return try JSONDecoder().decode([String].self, from: data)
    }
    guard source == .spotify else { throw OperationFailure("Up next supports Music and Spotify.") }
    guard !token.isEmpty else {
      throw OperationFailure("Sign in to Spotify in Settings → Music.")
    }
    var req = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/queue")!)
    req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    struct Entry: Decodable {
      struct Artist: Decodable { let name: String }
      let name: String
      let artists: [Artist]?
    }
    struct Response: Decodable { let queue: [Entry] }
    return try JSONDecoder().decode(Response.self, from: try await fetch(req)).queue.map {
      $0.name + " · " + ($0.artists?.first?.name ?? "Spotify")
    }
  }
}
struct MusicDetails: View {
  let session: Session
  let mode: MusicExtra
  let track: Track
  var lyrics: [Lyric] { player.lyrics }
  @State private var queue = [String]()
  @State private var message = "Send title and artist to LRCLIB to find timed lyrics."
  @State private var lookup = false
  var player: Player { session.store.player }
  var body: some View {
    VStack(spacing: 6) {
      Divider()
      if mode == .lyrics {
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
      } else {
        line(
          player.source == .music ? "Next in playlist order" : "Up next", 12, .semibold, player.tint
        )
        if queue.isEmpty {
          line(message, 12, .medium, .ash)
        } else {
          ScrollView {
            VStack(alignment: .leading) {
              ForEach(queue.indices, id: \.self) { i in
                line("\(i+1)   " + queue[i], 13, .medium).frame(
                  maxWidth: .infinity, alignment: .leading)
              }
            }
          }
        }
      }
    }.task(id: lookup) {
      do {
        if mode == .queue {
          message = "Loading…"
          queue = try await MusicLookup.queue(
            player.source,
            token: player.source == .spotify ? try await player.spotifyLogin.token() : "")
          message = "No upcoming tracks."
        } else if lookup {
          defer { lookup = false }
          let found = try await MusicLookup.lyrics(track)
          guard player.track?.key == track.key, !Task.isCancelled else { return }
          player.lyrics = found
          message = "No synced lyrics found. Try a local .lrc file."
        }
      } catch { message = error.localizedDescription }
    }
  }
}
