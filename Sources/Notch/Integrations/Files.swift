import AppKit
import QuickLookUI
import UniformTypeIdentifiers

extension Store {
  func capture(_ pasteboard: NSPasteboard) -> [URL] {
    if let files = pasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty
    {
      return files
    }
    do {
      let dir = root.appending(path: "Drops")
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      let part = UUID().uuidString.prefix(6)
      if let t = pasteboard.availableType(from: [.png, .tiff]),
        let data = pasteboard.data(forType: t)
      {
        let url = dir.appending(path: "Image-\(part).\(t == .png ? "png":"tiff")")
        try data.write(to: url)
        return [url]
      }
      if let str = pasteboard.string(forType: .URL) ?? pasteboard.string(forType: .string) {
        let url = dir.appending(path: "Clip-\(part).txt")
        try str.write(to: url, atomically: true, encoding: .utf8)
        return [url]
      }
    } catch {
      show(Notice(title: "Couldn’t save drop", text: error.localizedDescription, tab: .shelf))
    }
    return []
  }
  func share(_ urls: [URL]) {
    guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop),
      service.canPerform(withItems: urls)
    else {
      show(
        Notice(
          title: "AirDrop unavailable", text: "Check Wi-Fi, Bluetooth and the selected files.",
          tab: .shelf))
      return
    }
    service.perform(withItems: urls)
  }
  func preview(_ url: URL) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
    p.arguments = ["-p", url.path]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { NSWorkspace.shared.open(url) }
  }
}
