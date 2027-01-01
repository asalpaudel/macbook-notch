import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let directory = root.appending(path: ".build/Notch.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
guard let artwork = NSImage(contentsOf: root.appending(path: "Resources/Brand.svg")) else {
  fatalError("Cannot read artwork")
}
for size in [16, 32, 128, 256, 512] {
  for scale in 1...2 {
    let width = size * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    artwork.draw(
      in: NSRect(x: 0, y: 0, width: width, height: width), from: .zero, operation: .copy,
      fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(to: directory.appending(path: name))
  }
}
