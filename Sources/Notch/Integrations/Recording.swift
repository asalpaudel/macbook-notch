import ScreenCaptureKit
import SwiftUI

@Observable final class Recording {
  private(set) var active = false
  private(set) var paused = false
  private(set) var changing = false
  private(set) var time = RecordingTime()
  @ObservationIgnored private weak var store: Store?
  @ObservationIgnored private var stream: SCStream?
  @ObservationIgnored private var movie: MovieWriter?
  @ObservationIgnored private var stopRequested = false
  @ObservationIgnored private var file: URL?
  @ObservationIgnored var onFinished: (() -> Void)?

  func start(_ store: Store) {
    guard !active else { return }
    let alert = NSAlert()
    alert.messageText = "Record the main display?"
    alert.informativeText =
      "Captures the main screen without audio. MacBook Notch windows are excluded. Pause or stop in the notch or menu bar. The video is saved in Movies and added to Shelf."
    alert.addButton(withTitle: "Record screen")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    self.store = store
    time = RecordingTime()
    stopRequested = false
    active = true
    changing = true
    (NSApp.delegate as? AppDelegate)?.applyPrivacy()
    Task { @MainActor in
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(
          false, onScreenWindowsOnly: false)
        guard !stopRequested,
          let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }),
          let app = content.applications.first(where: { $0.processID == getpid() })
        else {
          await finish()
          return
        }
        let url = URL.moviesDirectory.appending(
          path: "Notch " + UUID().uuidString.prefix(8) + ".mov")
        file = url
        movie = try MovieWriter(display: display, app: app, file: url) { [weak self] stream in
          if self?.stream === stream { self?.stop() }
        }
        try await resume()
      } catch { await finish() }
    }
  }

  @MainActor private func resume() async throws {
    guard let movie else { return }
    let next = try movie.makeStream()
    stream = next
    try await next.startCapture()
    time.resume(ProcessInfo.processInfo.systemUptime)
    paused = false
    changing = false
    if stopRequested { stop() }
  }
  func togglePause() {
    guard active, !changing else { return }
    changing = true
    Task { @MainActor in
      do {
        if paused {
          if stopRequested { await finish() } else { try await resume() }
        } else {
          movie?.pause()
          time.pause(ProcessInfo.processInfo.systemUptime)
          try await stream?.stopCapture()
          stream = nil
          paused = true
          changing = false
          if stopRequested { stop() }
        }
      } catch { await finish() }
    }
  }
  func stop() {
    guard active else { return }
    stopRequested = true
    guard !changing else { return }
    changing = true
    Task { @MainActor in await finish() }
  }
  @MainActor private func finish() async {
    changing = true
    movie?.pause()
    try? await stream?.stopCapture()
    stream = nil
    let saved = await movie?.finish() == true
    movie = nil
    paused = false
    changing = false
    active = false
    (NSApp.delegate as? AppDelegate)?.applyPrivacy()
    if saved, let file {
      store?.data.add([file])
      store?.show(.init(title: "Recording saved", text: file.lastPathComponent, tab: .shelf))
    } else {
      if let file, (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 0 {
        try? FileManager.default.removeItem(at: file)
      }
      store?.show(
        .init(
          title: "No video saved", text: "Check Screen Recording access and available space.",
          tab: .shelf))
    }
    file = nil
    onFinished?()
    onFinished = nil
  }
}

struct RecordingStrip: View {
  let recording: Recording
  let height: CGFloat
  var body: some View {
    Wings(height: height) {
      HStack(spacing: 6) {
        Circle().fill(recording.paused ? Color.sun : .red).frame(width: 8, height: 8)
        if recording.changing {
          line("…", 13, .semibold)
        } else if recording.paused {
          line("Paused", 12, .medium, .sun)
        } else {
          TimelineView(.periodic(from: .now, by: 1)) { _ in
            line(
              clock(Int(recording.time.elapsed(ProcessInfo.processInfo.systemUptime))), 13,
              .semibold
            ).monospacedDigit()
          }
        }
      }
    } right: {
      HStack(spacing: 6) {
        tool(
          recording.paused ? "Resume" : "Pause", recording.paused ? "play.fill" : "pause.fill", 14,
          .white, recording.togglePause
        )
        .disabled(recording.changing)
        tool("Stop recording", "stop.circle.fill", 20, .red, recording.stop)
      }
    }.frame(width: 366, height: height).background(.black, in: Outline(w: 366, h: height))
      .buttonStyle(SoftButton())
  }
}
