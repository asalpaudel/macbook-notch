import AppKit
import Observation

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
  case toggle, next, previous
  case seek(Double)
  case volume(Double)
  case shuffle
  func command(for source: Source) -> String {
    switch self {
    case .toggle: return source.browser ? "v.paused?v.play():v.pause()" : "a.playpause()"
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
        (()=>{const v=document.querySelector("video,audio"); if(!v)return ""; \(command);
        return JSON.stringify({title:document.title,artist:location.hostname,playing:!v.paused,seconds:v.currentTime,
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
  static func run(_ script: String) -> Data? {
    let proc = Process()
    let pipe = Pipe()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    proc.arguments = ["-l", "JavaScript", "-e", script]
    proc.standardOutput = pipe
    proc.standardError = FileHandle.nullDevice
    do { try proc.run() } catch { return nil }
    let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
    proc.waitUntilExit()
    return proc.terminationStatus == 0 ? bytes : nil
  }
}
@Observable final class Player {
  var source: Source? = Source(rawValue: UserDefaults.standard.string(forKey: "source") ?? "")
  var track: Track?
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
    source = s
    track = nil
    art = nil
    message = "Choose a player to start."
    UserDefaults.standard.set(s?.rawValue, forKey: "source")
    guard let s, let url = s.url else { return }
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in
      DispatchQueue.main.async { self.refresh() }
    }
  }
  func refresh(_ action: Playback? = nil) {
    guard let s = source, !pending || action != nil else { return }
    guard !NSRunningApplication.runningApplications(withBundleIdentifier: s.id).isEmpty else {
      track = nil
      art = nil
      message = "Open \(s.rawValue) to start."
      return
    }
    request += 1
    let token = request
    pending = true
    worker.async {
      let t = MediaBridge.run(MediaBridge.script(s, action)).flatMap {
        try? JSONDecoder().decode(Track.self, from: $0)
      }.flatMap { track -> Track? in
        guard track.seconds.isFinite, track.total.isFinite, (0...1e9).contains(track.total),
          (0...1).contains(track.volume), !track.title.isEmpty
        else { return nil }
        return track
      }
      DispatchQueue.main.async {
        guard self.request == token else { return }
        self.pending = false
        let changed = t?.key != self.track?.key
        self.track = t
        self.sampled = Date()
        self.message =
          s.browser
          ? "Check active tab and browser permissions."
          : "Start playback or check Automation access."
        if changed {
          self.art = nil
          if let t { self.cover(t, s) }
        }
      }
    }
  }
  private func cover(_ song: Track, _ s: Source) {
    let apply: (Data) -> Void = { data in
      DispatchQueue.main.async {
        if self.track?.key == song.key && self.source == s { self.art = NSImage(data: data) }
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
