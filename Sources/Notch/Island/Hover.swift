import SwiftUI

struct Geometry {
  static func barHeight(inset: CGFloat, visibleTop: CGFloat, pixelScale: CGFloat) -> CGFloat {
    let fallback = inset > 0 ? ceil(inset) : NSStatusBar.system.thickness
    let height = visibleTop > 0 && visibleTop >= inset ? visibleTop : fallback
    return (height * pixelScale).rounded() / pixelScale
  }
  var screen: CGRect
  var scale: CGFloat
  init(_ screen: CGRect, cameraWidth: CGFloat, top: CGFloat) {
    self.screen = screen
    scale = max(1, max(cameraWidth / 184, top / 33))
  }
  func rect(_ size: CGSize) -> CGRect {
    let w = size.width * scale
    let h = size.height * scale
    return CGRect(x: screen.midX - w / 2, y: screen.maxY - h, width: w, height: h)
  }
}
struct HoverState {
  var since: TimeInterval?
  var leaving: TimeInterval?
  var requireExit = false
  enum Action { case open, close, none }
  mutating func sample(time: TimeInterval, inside: Bool, opened: Bool, delay: Double, keep: Bool)
    -> Action
  {
    if inside {
      leaving = nil
      guard !opened, !requireExit else {
        since = nil
        return .none
      }
      if since == nil { since = time }
      if time - (since ?? time) >= delay {
        since = nil
        return .open
      }
    } else {
      since = nil
      requireExit = false
      guard opened, !keep else {
        leaving = nil
        return .none
      }
      if leaving == nil { leaving = time }
      if time - (leaving ?? time) >= 0.4 {
        leaving = nil
        return .close
      }
    }
    return .none
  }
}

struct SwipeGesture {
  private var distance: CGFloat = 0
  private var triggered = false
  mutating func consume(_ delta: CGFloat, natural: Bool) -> Bool? {
    guard !triggered else { return nil }
    distance += delta
    guard abs(distance) > 45 else { return nil }
    triggered = true
    return natural ? distance < 0 : distance > 0
  }
}
