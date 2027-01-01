import CryptoKit
import SwiftUI
import Testing

@testable import Notch

struct FeatureTests {
  @Test func swipeThresholdAndDirection() {
    var swipe = SwipeGesture()
    let small = swipe.consume(-15, natural: true)
    let next = swipe.consume(-35, natural: true)
    let duplicate = swipe.consume(-90, natural: true)
    #expect(small == nil)
    #expect(next == true)
    #expect(duplicate == nil)
    var reverse = SwipeGesture()
    let previous = reverse.consume(-90, natural: false)
    #expect(previous == false)
  }
  @Test func savedTabOrder() {
    #expect(Tab.ordered("Notes,Today,Notes,Removed") == [.notes, .today, .music, .shelf, .clips])
    #expect(Tab.ordered("") == Tab.allCases)
  }
  @Test func fullscreenGeometry() {
    let frame = CGRect(x: -1920, y: 40, width: 1920, height: 1080)
    #expect(Fullscreen.covers(frame, screen: frame))
    #expect(!Fullscreen.covers(frame.offsetBy(dx: 1920, dy: 0), screen: frame))
    #expect(!Fullscreen.covers(frame.insetBy(dx: 0, dy: 21), screen: frame))
  }
  @Test func multiTimestampLyrics() {
    let text = "[ar:Someone]\n[01:01.05][00:05.4] Repeat\n[00:06] Next\n[00:70]bad"
    #expect(
      Lyric.parse(text) == [
        .init(time: 5.4, text: "Repeat"), .init(time: 6, text: "Next"),
        .init(time: 61.05, text: "Repeat"),
      ])
  }
  @Test func staleEditorsCannotOverwriteNotes() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = Store(folder: root)
    let note = Note(title: "First")
    store.data.notes = [note]
    let binding = store.editableNote(note.id)
    store.data.notes.insert(Note(title: "Second"), at: 0)
    binding.wrappedValue.body = "Edited"
    #expect(store.data.notes[0].body.isEmpty)
    #expect(store.data.notes[1].body == "Edited")
    store.data.notes[1] = try NoteCipher.seal(note, with: SymmetricKey(size: .bits256))
    binding.wrappedValue = note
    #expect(store.data.notes[1].sealed != nil)
    #expect(store.data.notes[1].title.isEmpty)
    store.flush()
  }
  @Test func persistedNotes() throws {
    let key = SymmetricKey(size: .bits256)
    let note = Note(title: "private title", body: "private text")
    let locked = try NoteCipher.seal(note, with: key)
    let bytes = try JSONEncoder().encode(Library(notes: [locked]))
    #expect(!String(decoding: bytes, as: UTF8.self).contains("private"))
    let loaded = try JSONDecoder().decode(Library.self, from: bytes).notes[0]
    let opened = try NoteCipher.open(loaded, with: key)
    #expect(opened.title == note.title && opened.body == note.body)
    #expect(loaded.name == "Locked note")
    #expect(throws: (any Error).self) {
      try NoteCipher.open(loaded, with: SymmetricKey(size: .bits256))
    }
  }
  @Test func offlineLinkValidation() {
    #expect(FileJob.web("https://example.com/art.png") != nil)
    #expect(FileJob.web("file:///tmp/private") == nil)
    #expect(FileJob.web("https://user:pass@example.com") == nil)
  }
  @Test func transferWithoutReplacement() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let folder = root.appending(path: "copies")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = root.appending(path: "test.bin")
    let bytes = Data(repeating: 15, count: 1_100_000)
    try bytes.write(to: source)
    let progress = Progress(totalUnitCount: -1)
    let output = try FileJob.copyFile(source, to: folder, progress: progress)
    #expect(progress.fractionCompleted == 1)
    #expect(try Data(contentsOf: output) == bytes)
    #expect(throws: OperationFailure.self) {
      try FileJob.copyFile(source, to: folder, progress: progress)
    }
  }
  @Test func developerActivity() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let file = root.appending(path: "codex")
    try "running 0".write(to: file, atomically: true, encoding: .utf8)
    #expect(Activity.read(root, .codex)?.state == .running)
    try "failed 0".write(to: file, atomically: true, encoding: .utf8)
    #expect(Activity.read(root, .codex)?.state == .failed)
    #expect(Activity.read(root, .build) == nil)
  }
  @Test func localhostOnly() {
    let input = "p111\ncnode\nn127.0.0.1:3000\nn[::1]:3000\nn*:5000\nn192.168.1.20:8080\nn*:99999"
    #expect(LocalServer.parse(input).map(\.port) == [3000, 5000])
  }
  @Test func airPods() {
    let fixture =
      #"{"SPBluetoothDataType":[{"device_connected":[{"AirPods Pro":{"device_batteryLevelLeft":"65%","device_batteryLevelRight":"59%"}}]}]}"#
    #expect(AirPods.parse(Data(fixture.utf8)) == "L 65%  R 59%")
  }
  @Test func callLabels() {
    #expect(IncomingCall.valid(labels: ["Incoming FaceTime call"]))
    #expect(!IncomingCall.valid(labels: ["Calendar invitation", "Accept", "Decline"]))
  }
  @Test func audioBands() {
    let samples = (0..<1024).map { Float(sin(2 * Double.pi * 550 * Double($0) / 48000) * 0.05) }
    let bands = samples.withUnsafeBufferPointer {
      Spectrum.bands($0.baseAddress!, count: $0.count, channels: 1, rate: 48000)
    }
    #expect(bands[2] > bands[5])
    #expect(bands.count == 6)
  }
  @Test func compressedCopy() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let input = root.appending(path: "original.png")
    let rep = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 48, pixelsHigh: 24, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      ))
    let data = try #require(rep.representation(using: .png, properties: [:]))
    try data.write(to: input)
    let result = try ImageAction.compress.run(input, folder: root)
    #expect(result.pathExtension == "jpg")
    #expect(try NSBitmapImageRep(data: Data(contentsOf: result))?.pixelsWide == 48)
    #expect(try Data(contentsOf: input) == data)
  }
}
