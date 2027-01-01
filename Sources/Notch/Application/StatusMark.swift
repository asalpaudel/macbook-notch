import AppKit

enum StatusMark {
  static let image: NSImage = {
    let mark = NSImage(size: NSSize(width: 21, height: 17), flipped: true) { _ in
      let path = NSBezierPath()
      path.windingRule = .evenOdd
      path.move(to: .init(x: 1, y: 2))
      path.line(to: .init(x: 20, y: 2))
      path.curve(
        to: .init(x: 21, y: 3), controlPoint1: .init(x: 20.6, y: 2),
        controlPoint2: .init(x: 21, y: 2.4))
      path.curve(
        to: .init(x: 19, y: 6), controlPoint1: .init(x: 21, y: 4.2),
        controlPoint2: .init(x: 19, y: 4.1))
      path.curve(
        to: .init(x: 13.5, y: 15), controlPoint1: .init(x: 18.6, y: 12),
        controlPoint2: .init(x: 18.2, y: 15))
      path.line(to: .init(x: 7.5, y: 15))
      path.curve(
        to: .init(x: 2, y: 6), controlPoint1: .init(x: 2.8, y: 15),
        controlPoint2: .init(x: 2.4, y: 12))
      path.curve(
        to: .init(x: 0, y: 3), controlPoint1: .init(x: 2, y: 4.1),
        controlPoint2: .init(x: 0, y: 4.2))
      path.curve(
        to: .init(x: 1, y: 2), controlPoint1: .init(x: 0, y: 2.4),
        controlPoint2: .init(x: 0.4, y: 2))
      path.close()
      for (index, height) in [CGFloat(3), 5, 8, 5.5, 3].enumerated() {
        path.appendRoundedRect(
          .init(x: 3.75 + 3 * CGFloat(index), y: 8 - height / 2, width: 1.5, height: height),
          xRadius: 0.75, yRadius: 0.75)
      }
      NSColor.black.setFill()
      path.fill()
      return true
    }
    mark.isTemplate = true
    mark.accessibilityDescription = "MacBook Notch"
    return mark
  }()
}
