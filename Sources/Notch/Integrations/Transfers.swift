import SwiftUI
import UniformTypeIdentifiers

enum FileJob {
  case download(URL)
  case copy(URL, URL)
  case image(URL, ImageAction)
  case convert(URL, ImageFormat)
  case archive(URL, ArchiveAction)
  var title: String {
    switch self {
    case .download: "Downloading"
    case .copy: "Copying"
    case .image(_, let action): action.rawValue
    case .convert: "Converting"
    case .archive(_, let action): action.rawValue
    }
  }
  static func web(_ raw: String) -> URL? {
    guard let u = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
      u.scheme?.lowercased() == "https", u.host?.isEmpty == false, u.user == nil, u.password == nil
    else { return nil }
    return u
  }
  static func copyFile(_ source: URL, to folder: URL, progress: Progress) throws -> URL {
    let fm = FileManager.default
    let destination = folder.appendingPathComponent(source.lastPathComponent)
    guard !fm.fileExists(atPath: destination.path) else {
      throw OperationFailure("A file with that name already exists.")
    }
    let info = try source.resourceValues(forKeys: [
      .fileSizeKey, .isRegularFileKey, .isDirectoryKey,
    ])
    if info.isDirectory == true {
      guard
        !folder.resolvingSymlinksInPath().pathComponents.starts(
          with: source.resolvingSymlinksInPath().pathComponents)
      else { throw OperationFailure("Choose a folder outside the source.") }
      try fm.copyItem(at: source, to: destination)
      return destination
    }
    guard info.isRegularFile == true else { throw OperationFailure("Choose a regular file.") }
    let temp = folder.appendingPathComponent("." + UUID().uuidString + ".partial")
    try Data().write(to: temp, options: .withoutOverwriting)
    defer { try? fm.removeItem(at: temp) }
    progress.totalUnitCount = Int64(info.fileSize ?? 0)
    let reader = try FileHandle(forReadingFrom: source)
    defer { try? reader.close() }
    let writer = try FileHandle(forWritingTo: temp)
    defer { try? writer.close() }
    while let data = try reader.read(upToCount: 1024 * 1024), !data.isEmpty {
      if progress.isCancelled { throw CancellationError() }
      try writer.write(contentsOf: data)
      progress.completedUnitCount += Int64(data.count)
    }
    try writer.synchronize()
    guard copyfile(source.path, temp.path, nil, copyfile_flags_t(COPYFILE_METADATA)) == 0 else {
      throw OperationFailure("Could not preserve the file’s metadata.")
    }
    try fm.moveItem(at: temp, to: destination)
    return destination
  }
}
@Observable final class Transfers {
  private(set) var current: FileJob?
  private(set) var fraction: Double?
  private(set) var result: String?
  @ObservationIgnored private var progress = Progress(totalUnitCount: -1)
  @ObservationIgnored private var download: URLSessionDownloadTask?
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var queued = ArraySlice<FileJob>()
  @ObservationIgnored private var destination: String?
  func runBatch(_ jobs: [FileJob], store: Store) {
    guard current == nil, let first = jobs.first else { return }
    queued = jobs.dropFirst()
    destination = store.data.currentShelf
    run(first, store: store)
  }
  func cancel() {
    queued = []
    destination = nil
    progress.cancel()
    download?.cancel()
  }
  func run(_ job: FileJob, store: Store) {
    guard current == nil else { return }
    let shelf = destination ?? store.data.currentShelf
    let folder = store.root.appending(path: "Shelf output")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    } catch {
      result = error.localizedDescription
      queued = []
      destination = nil
      return
    }
    progress = Progress(totalUnitCount: -1)
    current = job
    result = nil
    fraction = nil
    let finish: (Result<URL, Error>) -> Void = { outcome in
      DispatchQueue.main.async {
        self.current = nil
        self.timer?.invalidate()
        self.timer = nil
        self.download = nil
        switch outcome {
        case .success(let url):
          if case .copy = job {
            self.result = "Copied · " + url.lastPathComponent
          } else {
            store.data.insert([url], into: shelf)
            self.result = "Added · " + url.lastPathComponent
          }
          if let next = self.queued.popFirst() {
            self.run(next, store: store)
            return
          }
          store.show(.init(title: "Shelf", text: self.result ?? "Complete", tab: .shelf))
        case .failure(let e):
          self.result = e.localizedDescription
          store.show(.init(title: "Transfer stopped", text: e.localizedDescription, tab: .shelf))
        }
        self.queued = []
        self.destination = nil
      }
    }
    if case .download(let url) = job {
      let task = URLSession.shared.downloadTask(with: url) { location, response, error in
        finish(
          Result {
            if let error { throw error }
            guard let location, let r = response as? HTTPURLResponse,
              (200..<300).contains(r.statusCode), r.url?.scheme == "https"
            else { throw OperationFailure("Download failed. Check the link.") }
            let name = r.suggestedFilename ?? "Download"
            let file = folder.appendingPathComponent(
              String(UUID().uuidString.prefix(6)) + "-" + (name as NSString).lastPathComponent)
            try (location as NSURL).setResourceValue(
              [
                kLSQuarantineAgentNameKey as String: "MacBook Notch",
                kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload,
              ] as NSDictionary, forKey: .quarantinePropertiesKey)
            try FileManager.default.moveItem(at: location, to: file)
            return file
          })
      }
      download = task
      progress = task.progress
      task.resume()
    } else {
      let state = progress
      DispatchQueue.global(qos: .userInitiated).async {
        finish(
          Result {
            switch job {
            case .convert(let url, let format): return try format.run(url, folder: folder)
            case .archive(let url, let action): return try action.run(url, folder: folder)
            case .image(let url, let action): return try action.run(url, folder: folder)
            case .copy(let url, let folder):
              return try FileJob.copyFile(url, to: folder, progress: state)
            default: throw OperationFailure("Unsupported job.")
            }
          })
      }
    }
    timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
      guard let self else { return }
      if self.progress.totalUnitCount > 0 {
        self.fraction = min(1, max(0, self.progress.fractionCompleted))
      }
    }
  }
}
extension Session {
  func downloadLink() {
    inDialog = true
    defer { inDialog = false }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Download to Shelf"
    alert.informativeText =
      "Enter a direct HTTPS link. The file stays in Shelf output until removed in Finder."
    let field = NSTextField(frame: .init(x: 0, y: 0, width: 320, height: 24))
    field.placeholderString = "https://…"
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    alert.addButton(withTitle: "Download")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    guard let url = FileJob.web(field.stringValue) else {
      store.show(.init(title: "Invalid link", text: "Enter a direct HTTPS link.", tab: .shelf))
      return
    }
    store.jobs.run(.download(url), store: store)
  }
  func copyFile(_ item: Item) {
    let picker = NSOpenPanel()
    picker.canChooseFiles = false
    picker.canChooseDirectories = true
    picker.prompt = "Copy here"
    inDialog = true
    defer { inDialog = false }
    NSApp.activate(ignoringOtherApps: true)
    if picker.runModal() == .OK, let folder = picker.url {
      store.jobs.run(.copy(item.url, folder), store: store)
    }
  }
}
struct ShelfActions: View {
  let item: Item
  let session: Session
  var body: some View {
    let store = session.store
    Group {
      if let folders = store.data.destinations, !folders.isEmpty {
        Menu("Copy to pinned folder") {
          ForEach(folders, id: \.self) { url in
            Button(url.lastPathComponent) { store.jobs.run(.copy(item.url, url), store: store) }
              .help(url.path)
          }
        }
      }
      if store.data.names.count > 1 {
        Menu("Add to shelf") {
          ForEach(store.data.names.filter { $0 != store.data.currentShelf }, id: \.self) { key in
            Button(key) { store.data.insert([item.url], into: key) }
          }
        }
      }
      Button("Create ZIP") { store.jobs.run(.archive(item.url, .zip), store: store) }
      if item.url.pathExtension.lowercased() == "zip" {
        Button("Extract ZIP") { store.jobs.run(.archive(item.url, .unzip), store: store) }
      }
      Button("Copy to folder…") { session.copyFile(item) }
      if UTType(filenameExtension: item.url.pathExtension)?.conforms(to: .image) == true {
        Menu("Convert image") {
          ForEach(ImageFormat.allCases, id: \.self) { format in
            Button(format.rawValue) { store.jobs.run(.convert(item.url, format), store: store) }
          }
        }
        ForEach(ImageAction.allCases, id: \.self) { action in
          Button(action.rawValue) { store.jobs.run(.image(item.url, action), store: store) }
        }
      }
    }.disabled(store.jobs.current != nil)
  }
}
struct TransferStatus: View {
  let jobs: Transfers
  var body: some View {
    HStack(spacing: 7) {
      if let job = jobs.current {
        ProgressView(value: jobs.fraction).progressViewStyle(.linear).frame(width: 68)
        line(job.title, 12, .medium, .sky)
        if let f = jobs.fraction { line("\(Int(f*100))%", 12) }
        if case .download = job { tool("Cancel", "xmark", 10) { jobs.cancel() } }
      } else {
        line(jobs.result ?? "Drag out to use", 12, .medium, .ash).help(jobs.result ?? "")
      }
    }
  }
}
