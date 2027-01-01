import AppKit
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import Vision

struct OperationFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum ImageAction: String, CaseIterable {
  case compress = "Compress to JPEG"
  case isolate = "Remove background"
  case read = "Extract text"
  func run(_ url: URL, folder: URL) throws -> URL {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: self == .compress ? 2560 : 6000,
        ] as CFDictionary)
    else { throw OperationFailure("Choose a readable image.") }
    let handler = VNImageRequestHandler(cgImage: image)
    let base = folder.appending(
      path: url.deletingPathExtension().lastPathComponent + "-" + UUID().uuidString.prefix(6))
    let context = CIContext()
    switch self {
    case .read:
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.automaticallyDetectsLanguage = true
      try handler.perform([request])
      let text =
        request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        ?? ""
      guard !text.isEmpty else { throw OperationFailure("No readable text found.") }
      let file = base.appendingPathExtension("txt")
      try text.write(to: file, atomically: true, encoding: .utf8)
      return file
    case .compress:
      let file = base.appendingPathExtension("jpg")
      let input = CIImage(cgImage: image)
      let back = CIImage(color: .white).cropped(to: input.extent)
      try context.writeJPEGRepresentation(
        of: input.composited(over: back), to: file, colorSpace: CGColorSpaceCreateDeviceRGB(),
        options: [.init(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.72])
      return file
    case .isolate:
      let request = VNGenerateForegroundInstanceMaskRequest()
      try handler.perform([request])
      guard let mask = request.results?.first, !mask.allInstances.isEmpty else {
        throw OperationFailure("No foreground subject found.")
      }
      let result = try mask.generateMaskedImage(
        ofInstances: mask.allInstances, from: handler, croppedToInstancesExtent: false)
      let file = base.appendingPathExtension("png")
      try context.writePNGRepresentation(
        of: CIImage(cvPixelBuffer: result), to: file, format: .RGBA8,
        colorSpace: CGColorSpaceCreateDeviceRGB())
      return file
    }
  }
}
final class Screenshots {
  private let query = NSMetadataQuery()
  private var since = Date()
  private weak var store: Store?
  init(_ store: Store) {
    self.store = store
    query.searchScopes = [NSMetadataQueryLocalComputerScope]
    NotificationCenter.default.addObserver(
      self, selector: #selector(changed), name: .NSMetadataQueryDidUpdate, object: query)
    NotificationCenter.default.addObserver(
      self, selector: #selector(changed), name: .NSMetadataQueryDidFinishGathering, object: query)
  }
  func enable(_ on: Bool) {
    query.stop()
    guard on else { return }
    since = Date()
    query.predicate = NSPredicate(
      format: "kMDItemIsScreenCapture == 1 AND kMDItemFSCreationDate >= %@", since as NSDate)
    query.start()
  }
  @objc private func changed(_ note: Notification) {
    guard !query.isStopped else { return }
    let added =
      note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem]
      ?? (note.name == .NSMetadataQueryDidFinishGathering
        ? query.results.compactMap { $0 as? NSMetadataItem } : [])
    let files = added.compactMap { $0.value(forAttribute: NSMetadataItemURLKey) as? URL }.filter {
      $0.isFileURL
    }
    if !files.isEmpty { store?.data.insert(files, into: Library.tray) }
  }
}
