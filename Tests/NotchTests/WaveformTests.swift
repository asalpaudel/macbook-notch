import SwiftUI
import Testing

@testable import Notch

struct WaveformTests {
  @MainActor @Test func playbackInLowPowerMode() throws {
    _ = NSApplication.shared
    let player = Player()
    player.lowPower = true
    let host = NSHostingView(rootView: Wave(playing: true, player: player))
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 24, height: 20),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.contentView = host
    panel.alphaValue = 0.01
    panel.hasShadow = false
    panel.orderBack(nil)
    defer { panel.orderOut(nil) }
    func refresh() {
      RunLoop.main.run(until: Date().addingTimeInterval(0.1))
      host.layoutSubtreeIfNeeded()
      CATransaction.flush()
    }
    func bars(in layer: CALayer) -> [CALayer] {
      let children = layer.sublayers ?? []
      if children.count == 6 && children.allSatisfy({ $0.cornerRadius == 1.3 }) { return children }
      return children.flatMap { bars(in: $0) }
    }
    refresh()
    let layers = bars(in: try #require(host.layer))
    try #require(layers.count == 6)
    let key = "transform.scale.y"
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      #expect(layers.allSatisfy { $0.animation(forKey: key) == nil })
      return
    }
    #expect(
      layers.allSatisfy { $0.animation(forKey: key)?.preferredFrameRateRange.preferred == 15 })
    let before = layers.compactMap { $0.presentation()?.transform.m22 }
    refresh()
    let after = layers.compactMap { $0.presentation()?.transform.m22 }
    #expect(before.count == 6 && after.count == 6)
    #expect(before != after)
    player.lowPower = false
    refresh()
    #expect(
      layers.allSatisfy { $0.animation(forKey: key)?.preferredFrameRateRange.preferred == 30 })
    player.spectrum.levels = [4, 5, 6, 7, 8, 9]
    refresh()
    #expect(layers.allSatisfy { $0.animation(forKey: key) == nil })
    #expect(layers.map { $0.bounds.height } == [4, 5, 6, 7, 8, 9])
    player.spectrum.levels = nil
    player.lowPower = true
    player.wave = .dots
    refresh()
    #expect(layers.allSatisfy { $0.animation(forKey: "position.y") != nil })
    host.rootView = Wave(playing: false, player: player)
    refresh()
    #expect(layers.allSatisfy { $0.animationKeys()?.isEmpty != false })
  }
}
