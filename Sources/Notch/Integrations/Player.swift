import Observation
import SwiftUI

enum Source: String, CaseIterable {
  case music = "Music"
  case spotify = "Spotify"
  case chrome = "Google Chrome"
  case safari = "Safari"
  var id: String {
    switch self {
    case .music: "com.apple.Music"
    case .spotify: "com.spotify.client"
    case .chrome: "com.google.Chrome"
    case .safari: "com.apple.Safari"
    }
  }
  var browser: Bool { self == .chrome || self == .safari }
  var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
}
struct Track: Decodable {
  var title: String
  var artist: String
  var playing: Bool
  var seconds: Double
  var total: Double
  var volume: Double
  var shuffle: Bool
  var art: String
  var key: String { title + "\n" + artist }
}
enum Playback {
  case toggle, next, previous, pause
  case seek(Double)
  case volume(Double)
  case shuffle
  func command(for source: Source) -> String {
    switch self {
    case .toggle: return source.browser ? "v.paused?v.play():v.pause()" : "a.playpause()"
    case .pause: return source.browser ? "v.pause()" : "a.pause()"
    case .next:
      return source.browser
        ? "document.querySelector('.ytp-next-button')?.click()" : "a.nextTrack()"
    case .previous: return source.browser ? "v.currentTime=0" : "a.previousTrack()"
    case .seek(let x): return source.browser ? "v.currentTime=\(x)" : "a.playerPosition=\(x)"
    case .volume(let x):
      return source.browser ? "v.volume=\(x);v.muted=false" : "a.soundVolume=\(Int(100*x))"
    case .shuffle:
      return source == .music
        ? "a.shuffleEnabled=!a.shuffleEnabled()" : "a.shuffling=!a.shuffling()"
    }
  }
}
enum MediaBridge {
  static func script(_ source: Source, _ action: Playback?) -> String {
    let command = action?.command(for: source) ?? ""
    let start = "const a=Application('\(source.id)'); if (!a.running()) throw Error('closed');"
    if source.browser {
      let page = """
        (()=>{const media=Array.from(document.querySelectorAll("video,audio"));const v=media.find(item=>!item.paused && !item.ended) || media[0]; if(!v)return ""; \(command);
        return JSON.stringify({title:navigator.mediaSession?.metadata?.title||document.title,artist:navigator.mediaSession?.metadata?.artist||location.hostname,playing:!v.paused,seconds:v.currentTime,
        total:Number.isFinite(v.duration)?v.duration:0,volume:v.muted?0:v.volume,shuffle:false,art:""})})()
        """
      let encoded = String(decoding: try! JSONEncoder().encode(page), as: UTF8.self)
      let query =
        source == .chrome
        ? "a.windows[0].activeTab.execute({javascript:\(encoded)})"
        : "a.doJavaScript(\(encoded),{in:a.windows[0].currentTab})"
      return start + "\n" + query
    }
    let music = source == .music
    return """
      \(start)
      \(command);
      const t=a.currentTrack;
      JSON.stringify({title:t.name()||"",artist:t.artist()||"",playing:a.playerState()=="playing",
      seconds:a.playerPosition()||0,total:(t.duration()||0)/\(music ? 1:1000),volume:a.soundVolume()/100,
      shuffle:!!a.\(music ? "shuffleEnabled":"shuffling")(),art:\(music ? "\"\"" : "t.artworkUrl()||\"\"")})
      """
  }
  static func run(_ script: String, input: Data? = nil) -> Data? {
    let proc = Process()
    let pipe = Pipe()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-l", "JavaScript", "-e", script]
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    let incoming = Pipe()
    if input != nil { proc.standardInput = incoming }
    do { try proc.run() } catch { return nil }
    if let input {
      try? incoming.fileHandleForWriting.write(contentsOf: input)
      try? incoming.fileHandleForWriting.close()
    }
    let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return proc.terminationStatus == 0 ? bytes : nil
  }
}
@Observable final class Player {
  var source: Source? = Source(rawValue: UserDefaults.standard.string(forKey: "source") ?? "")
  var automatic = UserDefaults.standard.string(forKey: "source") == nil
  var track: Track?
  var accent = Accent.artwork
  var wave = WaveStyle.bars
  private var artworkTint: Color = .peach
  var wallpaperTint: Color = .sky
  var tint: Color {
    accent == .artwork ? artworkTint : accent == .wallpaper ? wallpaperTint : accent.color
  }
  let spotifyLogin: SpotifyLogin
  init(spotifyLogin: SpotifyLogin = SpotifyLogin()) {
    self.spotifyLogin = spotifyLogin
  }
  @ObservationIgnored var loadQueue: (Source, String) async throws -> [QueueTrack] = PlaybackQueue
    .load
  @MainActor func upcoming(_ source: Source) async throws -> [QueueTrack] {
    guard source == .spotify else { return try await loadQueue(source, "") }
    let token = try await spotifyLogin.token()
    do {
      return try await loadQueue(.spotify, token)
    } catch PlaybackQueue.Failure.unauthorized {
      try Task.checkCancellation()
      let refreshed = try await spotifyLogin.token(rejected: token)
      do { return try await loadQueue(.spotify, refreshed) } catch PlaybackQueue.Failure
        .unauthorized
      {
        throw OperationFailure("Spotify rejected access. Check Settings → Music.")
      }
    }
  }
  @MainActor func playQueued(_ selection: QueueSelection, from expected: Source) async throws {
    guard expected == source, expected == queueSource else { throw CancellationError() }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      worker.async {
        continuation.resume(with: Result { try selection.play() })
      }
    }
    guard source == expected else { throw CancellationError() }
    refresh()
  }

  var queueSource: Source? {
    PlaybackQueue.source(source, configured: spotifyLogin.configured)
  }
  let sleep = MusicSleep()
  func scheduleSleep(_ minutes: Int) {
    guard let target = source else { return }
    sleep.schedule(minutes: minutes) { [weak self] in
      guard let self, self.source == target else { return }
      self.refresh(.pause)
    }
  }
  var lyricAttempt: String?
  var lyrics = [Lyric]()
  let spectrum = Spectrum()
  var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
  func detect() {
    select(nil)
    UserDefaults.standard.removeObject(forKey: "source")
    automatic = true
    refresh()
  }
  var art: NSImage?
  var message = "Choose a player to start."
  var position: Double {
    guard let t = track else { return 0 }
    return min(t.total, max(0, t.seconds + (t.playing ? Date().timeIntervalSince(sampled) : 0)))
  }
  private var sampled = Date()
  @ObservationIgnored private var request = 0
  @ObservationIgnored private var pending = false
  @ObservationIgnored private let worker = DispatchQueue(label: "Notch.media", qos: .userInitiated)
  func select(_ s: Source?) {
    request += 1
    pending = false
    automatic = false
    if source != s { sleep.cancel() }
    source = s
    lyricAttempt = nil
    track = nil
    lyrics = []
    art = nil
    message = "Choose a player to start."
    UserDefaults.standard.set(s?.rawValue ?? "off", forKey: "source")
    guard let s, let url = s.url else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in
      DispatchQueue.main.async { self.refresh() }
    }
  }
  func refresh(_ action: Playback? = nil) {
    guard !pending || action != nil else { return }
    var candidates =
      automatic && action == nil
      ? (source == .music ? [Source.music, .spotify] : [.spotify, .music])
      : [source].compactMap { $0 }
    if automatic && action == nil && UserDefaults.standard.bool(forKey: "browserDetection") {
      candidates += [.safari, .chrome]
    }
    let running = candidates.filter {
      !NSRunningApplication.runningApplications(withBundleIdentifier: $0.id).isEmpty
    }
    guard let first = running.first else {
      sleep.cancel()
      lyricAttempt = nil
      track = nil
      if !lyrics.isEmpty { lyrics = [] }
      art = nil
      message = automatic ? "Open Spotify or Music." : "Choose a player to start."
      return
    }
    request += 1
    let token = request
    pending = true
    worker.async {
      var best: (Source, Track)?
      for s in running {
        let t = MediaBridge.run(MediaBridge.script(s, action)).flatMap {
          try? JSONDecoder().decode(Track.self, from: $0)
        }.flatMap { track -> Track? in
          guard track.seconds.isFinite, track.total.isFinite, (0...1e9).contains(track.total),
            (0...1).contains(track.volume), !track.title.isEmpty
          else { return nil }
          return track
        }
        if let t, best == nil || t.playing { best = (s, t) }
        if best?.1.playing == true { break }
      }
      let s = best?.0 ?? first
      let t = best?.1
      DispatchQueue.main.async {
        guard self.request == token else { return }
        self.pending = false
        let changed = t?.key != self.track?.key || self.source != s
        if self.source != s { self.sleep.cancel() }
        self.source = s
        self.track = t
        self.sampled = Date()
        self.message =
          s.browser
          ? "Check active tab and browser permissions."
          : "Start playback or check Automation access."
        if changed {
          self.lyricAttempt = nil
          self.lyrics = []
          self.artworkTint = .peach
          self.art = nil
          if let t { self.cover(t, s) }
        }
      }
    }
  }
  private func cover(_ song: Track, _ s: Source) {
    let apply: (Data) -> Void = { data in
      DispatchQueue.main.async {
        if self.track?.key == song.key && self.source == s {
          self.art = ArtworkColor.thumbnail(data)
          self.artworkTint = ArtworkColor.tint(self.art)
        }
      }
    }
    if s == .spotify, let url = URL(string: song.art), url.scheme == "https" {
      URLSession.shared.dataTask(with: url) { data, _, _ in if let data { apply(data) } }.resume()
    } else if s == .music {
      worker.async {
        let code = """
          ObjC.import('Foundation')
          const app=Application('com.apple.Music');
          if (!app.running()) throw Error('closed');
          const bytes=app.currentTrack.artworks[0].rawData();
          ObjC.unwrap(bytes.base64EncodedStringWithOptions(0))
          """
        if let bytes = MediaBridge.run(code),
          let data = Data(base64Encoded: bytes, options: .ignoreUnknownCharacters)
        {
          apply(data)
        }
      }
    }
  }
}
