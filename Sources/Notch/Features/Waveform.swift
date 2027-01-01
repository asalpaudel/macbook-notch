import QuartzCore
import SwiftUI

struct Wave: View {
  let playing: Bool
  let player: Player
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    WaveformLayer(
      playing: playing, style: player.wave, tint: player.tint, levels: player.spectrum.levels,
      reduced: reduced, lowPower: player.lowPower
    ).frame(width: 24, height: 20)
  }
}

private struct WaveformLayer: NSViewRepresentable {
  let playing: Bool
  let style: WaveStyle
  let tint: Color
  let levels: [Double]?
  let reduced: Bool
  let lowPower: Bool
  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    view.wantsLayer = true
    for i in 0..<6 {
      let bar = CALayer()
      bar.position = CGPoint(x: 2 + CGFloat(i) * 4, y: 10)
      bar.cornerRadius = 1.3
      view.layer?.addSublayer(bar)
    }
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let bars = style == .bars
    let cadence: Float = lowPower ? 15 : 30
    for (i, bar) in (view.layer?.sublayers ?? []).prefix(6).enumerated() {
      let base = [7.0, 14, 18, 10, 16, 8][i]
      let level = playing ? levels?[i] ?? base : 3
      bar.backgroundColor = NSColor(tint).cgColor
      bar.bounds = CGRect(x: 0, y: 0, width: style == .line ? 3.8 : 2.6, height: bars ? level : 3)
      bar.position.y = bars ? 10 : 10 + (level - 10) * 0.55
      guard playing && !reduced && levels == nil else {
        bar.removeAllAnimations()
        continue
      }
      let key = bars ? "transform.scale.y" : "position.y"
      if bar.animation(forKey: key)?.preferredFrameRateRange.preferred == cadence { continue }
      bar.removeAllAnimations()
      let pulse = CABasicAnimation(keyPath: key)
      pulse.fromValue = bars ? 0.32 : 6.0
      pulse.toValue = bars ? 1.0 : 14.0
      pulse.preferredFrameRateRange = CAFrameRateRange(
        minimum: lowPower ? 10 : 20, maximum: cadence, preferred: cadence)
      pulse.duration = (lowPower ? 0.36 : 0.27) + Double((i * 7) % 5) * 0.051
      pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      pulse.autoreverses = true
      pulse.repeatCount = .infinity
      pulse.beginTime = CACurrentMediaTime() - Double(i) * 0.13
      bar.add(pulse, forKey: key)
    }
  }
}
