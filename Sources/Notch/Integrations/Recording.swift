import AppKit
import Observation

@Observable final class Recording {
  private(set) var active = false
  @ObservationIgnored private var process: Process?
  func stop() { if let process, process.isRunning { process.interrupt() } }
  func start(_ store: Store) {
    guard process == nil else { return }
    let alert = NSAlert()
    alert.messageText = "Record the main display?"
    alert.informativeText =
      "Everything visible on the main display will be recorded without sound. Notch windows will hide. Stop from the red menu bar icon. The movie will be saved to Movies and added to the Shelf."
    alert.addButton(withTitle: "Record screen")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let proc = Process()
    let output = URL.moviesDirectory.appending(
      path: "Notch " + UUID().uuidString.prefix(8) + ".mov")
    proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    proc.arguments = ["-v", "-D", "1", output.path]
    proc.standardError = FileHandle.nullDevice
    proc.terminationHandler = { [weak self, weak store] _ in
      DispatchQueue.main.async {
        guard let store, let self else { return }
        self.active = false
        self.process = nil
        (NSApp.delegate as? AppDelegate)?.applyPrivacy()
        if let size = try? output.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 {
          store.data.add([output])
          store.show(.init(title: "Recording saved", text: output.lastPathComponent, tab: .shelf))
        } else {
          store.show(
            .init(
              title: "Recording stopped",
              text: "Check Screen Recording access and available space.", tab: .shelf))
        }
      }
    }
    active = true
    process = proc
    (NSApp.delegate as? AppDelegate)?.applyPrivacy()
    do { try proc.run() } catch {
      process = nil
      active = false
      (NSApp.delegate as? AppDelegate)?.applyPrivacy()
      store.show(.init(title: "Could not record", text: error.localizedDescription, tab: .shelf))
    }
  }
}
