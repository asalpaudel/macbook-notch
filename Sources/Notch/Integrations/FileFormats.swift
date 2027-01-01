import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageFormat: String, CaseIterable {
  case png = "PNG"
  case jpeg = "JPEG"
  case heic = "HEIC"
  case tiff = "TIFF"
  var type: UTType {
    switch self {
    case .png: .png
    case .jpeg: .jpeg
    case .heic: .heic
    case .tiff: .tiff
    }
  }
  func run(_ url: URL, folder: URL) throws -> URL {
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 6000,
      ] as CFDictionary
    let result = folder.appending(
      path: url.deletingPathExtension().lastPathComponent + "-" + UUID().uuidString.prefix(6)
    ).appendingPathExtension(type.preferredFilenameExtension ?? rawValue.lowercased())
    guard let input = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options),
      let output = CGImageDestinationCreateWithURL(
        result as CFURL, type.identifier as CFString, 1, nil)
    else { throw OperationFailure("Cannot convert this image.") }
    CGImageDestinationAddImage(
      output, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
    guard CGImageDestinationFinalize(output) else {
      try? FileManager.default.removeItem(at: result)
      throw OperationFailure("Could not write " + rawValue)
    }
    return result
  }
}
enum ArchiveAction: String {
  case zip = "Creating ZIP"
  case unzip = "Extracting ZIP"
  private func execute(_ path: String, _ args: [String]) throws -> String {
    let job = Process()
    let pipe = Pipe()
    job.executableURL = URL(fileURLWithPath: path)
    job.arguments = args
    job.standardInput = FileHandle.nullDevice
    job.standardOutput = pipe
    job.standardError = FileHandle.nullDevice
    try job.run()
    var bytes = Data()
    while let part = try pipe.fileHandleForReading.read(upToCount: 65536), !part.isEmpty {
      bytes.append(part)
      if bytes.count > 4_000_000 {
        job.terminate()
        throw OperationFailure("Too many archive entries.")
      }
    }
    job.waitUntilExit()
    guard job.terminationStatus == 0 else {
      throw OperationFailure("Could not process the archive. Check file access and ZIP format.")
    }
    return String(decoding: bytes, as: UTF8.self)
  }
  static func allowed(_ listing: String) -> Bool {
    let entries = listing.split(separator: "\n")
    guard !entries.isEmpty, entries.count <= 10000 else { return false }
    var remaining = 2_000_000_000
    for item in entries {
      let parts = item.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)
      guard parts.count == 9, item.first == "-" || item.first == "d", let size = Int(parts[4]),
        size >= 0, size <= remaining, !parts[8].hasPrefix("/"),
        !parts[8].split(separator: "/").contains("..")
      else { return false }
      remaining -= size
    }
    return true
  }
  func run(_ url: URL, folder: URL) throws -> URL {
    let fm = FileManager.default
    let root = folder.appending(path: UUID().uuidString)
    try fm.createDirectory(
      at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    var complete = false
    defer { if !complete { try? fm.removeItem(at: root) } }
    switch self {
    case .zip:
      guard
        !root.resolvingSymlinksInPath().pathComponents.starts(
          with: url.resolvingSymlinksInPath().pathComponents)
      else { throw OperationFailure("Choose a folder outside Shelf output.") }
      let archive = root.appendingPathComponent(url.lastPathComponent + ".zip")
      _ = try execute(
        "/usr/bin/ditto", ["-c", "-k", "--keepParent", "--norsrc", url.path, archive.path])
      complete = true
      return archive
    case .unzip:
      let source = root.appending(path: "input.zip")
      try fm.copyItem(at: url, to: source)
      defer { try? fm.removeItem(at: source) }
      guard try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
        throw OperationFailure("Select the original archive.")
      }
      let output = root.appending(
        path: "Extracted " + url.deletingPathExtension().lastPathComponent)
      try fm.createDirectory(at: output, withIntermediateDirectories: false)
      let listing = try execute("/usr/bin/bsdtar", ["-tvf", source.path])
      guard Self.allowed(listing) else {
        throw OperationFailure("Use a ZIP of regular files under 2 GB without links.")
      }
      _ = try execute(
        "/usr/bin/bsdtar",
        [
          "-xkf", source.path, "--no-same-owner", "--no-same-permissions", "--no-xattrs", "-C",
          output.path,
        ])
      if let quarantine = try (source as NSURL).resourceValues(forKeys: [.quarantinePropertiesKey])[
        .quarantinePropertiesKey] as? NSDictionary
      {
        try (output as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
        if let files = fm.enumerator(at: output, includingPropertiesForKeys: nil) {
          for case let file as URL in files {
            try (file as NSURL).setResourceValue(quarantine, forKey: .quarantinePropertiesKey)
          }
        }
      }
      complete = true
      return output
    }
  }
}
