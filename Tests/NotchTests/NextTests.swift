import SwiftUI
import Testing

@testable import Notch

struct ResponsiveTests {
  @Test func fitMenuBar() {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = Session(Store(folder: folder))
    let screen = CGRect(x: -1512, y: 210, width: 1512, height: 982)
    let sizes: [(Double, Double, Double, Double)] = [
      (0, 0, 22, 1), (0, 0, 24, 2), (0, 0, 28, 1), (208, 37.5, 38, 2), (244, 37, 37, 2),
      (255, 40.5, 41, 2), (180, 32, 32, 2), (0, 0, 30, 1),
    ]
    for (width, inset, gap, backing) in sizes {
      let geometry = Geometry(screen, cameraWidth: width, top: inset)
      session.scale = geometry.scale
      session.barHeight = Geometry.barHeight(inset: inset, visibleTop: gap, pixelScale: backing)
      func fits() {
        let bounds = geometry.rect(session.size)
        #expect(abs(bounds.height - gap) < 0.001)
        #expect(abs(bounds.maxY - screen.maxY) < 0.001)
        #expect(bounds.midX == screen.midX)
        #expect(bounds.width >= width - 0.001)
      }
      session.store.hud = nil
      session.store.player.track = nil
      fits()
      session.store.player.track = Track(
        title: "Track", artist: "Artist", playing: true, seconds: 0, total: 60, volume: 1,
        shuffle: false, art: "")
      for layout in IslandLayout.allCases {
        session.look.preset(layout)
        fits()
      }
      session.store.data.timers = [Countdown(name: "A", end: Date().addingTimeInterval(10))]
      fits()
      session.store.data.timers = nil
      session.levelKeys.show(.init(kind: .volume, value: 0.3))
      fits()
      session.levelKeys.show(.init(kind: .brightness, value: 1))
      fits()
      session.levelKeys.clear()
      session.store.hud = .charge(50, true)
      fits()
    }
    #expect(Geometry.barHeight(inset: 37.5, visibleTop: 0, pixelScale: 2) == 38)
    session.store.flush()
  }
  @Test func displayPreferences() {
    let id = "NotchTests." + UUID().uuidString
    let prefs = UserDefaults(suiteName: id)!
    defer { prefs.removePersistentDomain(forName: id) }
    var profile = Appearance()
    profile.preset(.expanded)
    profile.wave = .dots
    profile.save("A", defaults: prefs)
    #expect(Appearance.load("A", defaults: prefs) == profile)
    #expect(Appearance.load("B", defaults: prefs) == Appearance())
  }
  @Test func calculator() {
    #expect(Calculation.evaluate("2 + 3 * (9 - 2)") == "23")
    #expect(Calculation.evaluate("45 × 12%") == "5.4")
    #expect(Calculation.evaluate("12 ÷ 0") == nil)
    #expect(Calculation.evaluate("shell()") == nil)
    #expect(Calculation.evaluate("(-3.2) * 5") == "-16")
  }
  @Test func timersPersistAndPause() throws {
    let start = Date()
    var a = Countdown(name: "Work", end: start.addingTimeInterval(90))
    let b = Countdown(name: "Rest", end: start.addingTimeInterval(30))
    a.toggle(start.addingTimeInterval(10))
    #expect(a.remaining(start.addingTimeInterval(60)) == 80)
    a.toggle(start.addingTimeInterval(60))
    #expect(a.remaining(start.addingTimeInterval(80)) == 60)
    let bytes = try JSONEncoder().encode(Library(timers: [a, b]))
    let stored = try JSONDecoder().decode(Library.self, from: bytes)
    #expect(stored.timers?.count == 2)
    #expect(stored.timers?.last?.remaining(start.addingTimeInterval(80)) == 0)
  }
  @Test func updateVersion() {
    let release = Release(tag_name: "v0.10.0", assets: [])
    #expect(release.newer(than: "0.9.3"))
    #expect(!release.newer(than: "0.10.0"))
    #expect(!release.newer(than: "1.0.0"))
    #expect(Release.version("v1.0.0-rc") == nil)
    let name = "MacBook-Notch-0.10.0.dmg"
    let invalid = Release(
      tag_name: "v0.10.0",
      assets: [.init(name: name, browser_download_url: URL(string: "https://example.com/" + name)!)]
    )
    #expect(invalid.download == nil)
  }
  @Test func spotifyCallback() {
    let request = "GET /callback?code=abc&state=ok HTTP/1.1\r\n"
    #expect(SpotifyOAuth.callback(request, state: "ok") == "abc")
    #expect(SpotifyOAuth.callback(request, state: "unrelated") == nil)
    #expect(SpotifyOAuth.callback("GET /?state=ok&code=abc HTTP/1.1", state: "ok") == nil)
  }
  @Test func noticeActions() {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = Store(folder: folder)
    let session = Session(store)
    var dismissed = false
    store.show(
      .init(
        title: "Notice", text: "Full content", tab: .today, isSample: true,
        closeBanner: { dismissed = true }))
    store.expandNotice()
    #expect(session.size.height == 226)
    store.dismissNotice()
    #expect(dismissed && session.surface == .compact)
  }
}
