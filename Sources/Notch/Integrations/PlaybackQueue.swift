import Foundation

struct QueueTrack: Decodable, Equatable {
  let title: String
  let artist: String
  let seconds: Int?
  var artwork: URL?
}

enum PlaybackQueue {
  private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }
  private static let network: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.httpMaximumConnectionsPerHost = 3
    config.timeoutIntervalForRequest = 12
    return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }()

  static func cover(_ url: URL) async -> Data? {
    guard let (bytes, response) = try? await network.data(from: url),
      (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 2_000_000,
      !Task.isCancelled
    else { return nil }
    return bytes
  }

  static func source(_ source: Source?, connected: Bool) -> Source? {
    switch source {
    case .music: .music
    case .spotify where connected: .spotify
    default: nil
    }
  }

  static func load(_ source: Source, token: String) async throws -> [QueueTrack] {
    try Task.checkCancellation()
    if source == .music {
      let js = """
        const a=Application('com.apple.Music');if(!a.running())throw Error();
        const p=a.currentPlaylist.tracks, start=a.currentTrack.index(), rows=[];
        const end=Math.min(start+12,p.length);
        for(let i=start;i<end;i++){
          const t=p[i];
          rows.push({title:t.name(),artist:t.artist()||"Unknown artist",seconds:Math.round(t.duration()||0)});
        }
        JSON.stringify(rows)
        """
      guard let data = MediaBridge.run(js) else { throw OperationFailure("No playlist available.") }
      return try JSONDecoder().decode([QueueTrack].self, from: data)
    }
    guard source == .spotify, !token.isEmpty else {
      throw OperationFailure("Sign in to Spotify in Settings → Music.")
    }
    var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/queue")!)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    let (data, response) = try await network.data(for: request)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200: return try spotify(data)
    case 204: return []
    case 401: throw OperationFailure("Reconnect Spotify in Settings → Music.")
    case 403: throw OperationFailure("Check account access in your Spotify dashboard.")
    case 429: throw OperationFailure("Spotify is busy. Try again in a minute.")
    default: throw OperationFailure("Couldn’t load the Spotify queue.")
    }
  }

  static func spotify(_ data: Data) throws -> [QueueTrack] {
    struct Cover: Decodable {
      let url: String
      let width: Int?
      var address: URL? {
        guard let link = URL(string: url), link.scheme == "https", let host = link.host,
          host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com"),
          link.user == nil, link.password == nil, link.port == nil
        else { return nil }
        return link
      }
    }
    struct Details: Decodable {
      let name: String?
      let images: [Cover]?
    }
    struct Item: Decodable {
      let name: String?
      let artists: [Details]?
      let album: Details?
      let images: [Cover]?
      let show: Details?
      let duration_ms: Int?
    }
    struct Response: Decodable { let queue: [Item?] }

    return try JSONDecoder().decode(Response.self, from: data).queue.compactMap { item in
      guard let item, let title = item.name?.nonempty else { return nil }
      let artist = item.artists?.compactMap { $0.name?.nonempty }.joined(separator: ", ")
      let covers = item.album?.images ?? item.images ?? item.show?.images ?? []
      let artwork = covers.filter { $0.address != nil }.min {
        ($0.width ?? .max) < ($1.width ?? .max)
      }?.address
      return QueueTrack(
        title: title, artist: artist?.nonempty ?? item.show?.name ?? "Spotify",
        seconds: item.duration_ms.map { $0 / 1000 }, artwork: artwork)
    }
  }
}
