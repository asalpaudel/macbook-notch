import SwiftUI
import Testing

@testable import Notch

struct UtilityTests {
  @Test func shelfMigration() throws {
    let original = Library(shelf: [Item(url: URL(fileURLWithPath: "/tmp/reference"))])
    let frozen = try JSONEncoder().encode(original)
    var library = try JSONDecoder().decode(Library.self, from: frozen)
    #expect(library.currentShelf == "Tray")
    let created = library.createShelf("Design")
    #expect(created)
    let duplicate = library.createShelf("design")
    #expect(!duplicate)
    library.add([URL(fileURLWithPath: "/tmp/draft")])
    library.currentItems[0].pinned = true
    library.prune(.distantFuture, hours: 1)
    #expect(library.shelf.isEmpty)
    #expect(library.currentItems.count == 1)
    library.removeShelf()
    #expect(library.shelf.first?.pinned == true)
  }
  @Test func zipRoundTrip() throws {
    let fm = FileManager.default
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: folder) }
    let source = folder.appending(path: "My Files")
    try fm.createDirectory(at: source, withIntermediateDirectories: true)
    try "test".write(to: source.appending(path: "My note.txt"), atomically: true, encoding: .utf8)
    let archive = try ArchiveAction.zip.run(source, folder: folder)
    let result = try ArchiveAction.unzip.run(archive, folder: folder)
    #expect(
      try String(contentsOf: result.appending(path: "My Files/My note.txt"), encoding: .utf8)
        == "test")
    #expect(!ArchiveAction.allowed("lrwxr-xr-x 0 501 20 12 Jan 2 12:00 link"))
    #expect(!ArchiveAction.allowed("-rw-r--r-- 0 501 20 12 Jan 2 12:00 ../file"))
  }
  @Test func conversion() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let input = root.appending(path: "original.png")
    let rep = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let data = try #require(rep.representation(using: .png, properties: [:]))
    try data.write(to: input)
    for format in [ImageFormat.jpeg, .png, .tiff] {
      let output = try format.run(input, folder: root)
      #expect(try NSBitmapImageRep(data: Data(contentsOf: output))?.pixelsWide == 96)
    }
    #expect(try Data(contentsOf: input) == data)
  }
  @Test func completionOnlyOnce() {
    var cycle = ChargeCycle()
    let flags = [98, 99, 100, 100, 99, 100].map { cycle.update(plugged: true, percent: $0) }
    #expect(flags == [false, false, true, false, false, false])
    var full = ChargeCycle()
    let initial = full.update(plugged: true, percent: 100)
    #expect(!initial)
  }
  @Test func spectrumStereo() throws {
    let analyzer = try #require(FrequencyAnalyzer(rate: 48000, framesPerSecond: 60))
    let signal = (0..<1024).flatMap { i -> [Float] in
      [0, Float(sin(Double(i) * 2 * Double.pi * 3200 / 48000)) * 0.2]
    }
    let bands = try #require(
      signal.withUnsafeBufferPointer { analyzer.push($0.baseAddress!, frames: 1024, channels: 2) })
    #expect(bands[4] > bands[1])
    #expect(bands.allSatisfy { (3...19).contains($0) })
  }
  @Test func audioGain() {
    let gain = GainControl(0.5)
    let samples: [Float] = [1, -1, 0.5, -0.5]
    var output = [Float](repeating: 0, count: 4)
    output.withUnsafeMutableBufferPointer { buffer in
      gain.render(
        samples, left: buffer.baseAddress!, right: buffer.baseAddress! + 1, stride: 2, frames: 2)
    }
    #expect(output == [0.5, -0.5, 0.25, -0.25])
    gain.set(0)
    output.withUnsafeMutableBufferPointer { buffer in
      gain.render(
        samples, left: buffer.baseAddress!, right: buffer.baseAddress! + 1, stride: 2, frames: 2)
    }
    #expect(output[2] == 0 && output[3] == 0)
  }
  @Test func routesInitiallyOff() {
    let mixer = AudioMixer()
    #expect(mixer.levels.isEmpty)
    mixer.reset()
    #expect(mixer.levels.isEmpty)
  }
}
