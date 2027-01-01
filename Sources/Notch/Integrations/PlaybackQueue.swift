import Foundation

struct QueueTrack: Decodable, Equatable {
  let title: String
  let artist: String
  let seconds: Int?
  var artwork: URL?
  var spotifyURI: String?
  var musicID: String?
  var playlistIndex: Int?

  func selection(for source: Source) -> QueueSelection? {
    switch source {
    case .spotify:
      guard let spotifyURI,
        spotifyURI.hasPrefix("spotify:track:") || spotifyURI.hasPrefix("spotify:episode:"),
        let id = spotifyURI.split(separator: ":", omittingEmptySubsequences: false).last,
        spotifyURI.filter({ $0 == ":" }).count == 2,
        id.count == 22, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
      else { return nil }
      return .spotify(spotifyURI)
    case .music:
      guard let musicID, !musicID.isEmpty, musicID.count <= 16,
        musicID.allSatisfy({ $0.isHexDigit }),
        let playlistIndex, playlistIndex >= 0
      else { return nil }
      return .music(id: musicID, index: playlistIndex)
    default: return nil
    }
  }
}

enum QueueSelection: Equatable {
  case spotify(String)
  case music(id: String, index: Int)

  func play(run: (String, Data?) -> Data? = MediaBridge.run) throws {
    let input: Data
    let action: String
    switch self {
    case .spotify(let uri):
      input = try JSONEncoder().encode(uri)
      action = """
        const a = Application("com.spotify.client");
        if (!a.running()) throw Error();
        a.playTrack(target);
        """
    case .music(let id, let index):
      struct Item: Encodable {
        let id: String
        let index: Int
      }
      input = try JSONEncoder().encode(Item(id: id, index: index))
      action = """
        const a = Application("com.apple.Music");
        if (!a.running()) throw Error();
        const t = a.currentPlaylist.tracks[target.index];
        if (t.persistentID() !== target.id) throw Error();
        a.play(t);
        """
    }
    let script = """
      ObjC.import("Foundation")
      const bytes = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
      const target = JSON.parse(ObjC.unwrap($.NSString.alloc.initWithDataEncoding(bytes,$.NSUTF8StringEncoding)));
      \(action)
      """
    guard run(script, input) != nil else {
      throw OperationFailure("Can’t play this song. Refresh the queue.")
    }
  }
}

enum PlaybackQueue {
  enum Failure: Error { case unauthorized }

  static func cover(_ url: URL) async -> Data? {
    guard let (bytes, response) = try? await SpotifyOAuth.network.data(from: url),
      (response as? HTTPURLResponse)?.statusCode == 200, bytes.count < 2_000_000,
      !Task.isCancelled
    else { return nil }
    return bytes
  }

  static func source(_ source: Source?, configured: Bool) -> Source? {
    switch source {
    case .music: .music
    case .spotify where configured: .spotify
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
          rows.push({musicID:t.persistentID(),playlistIndex:i,title:t.name(),artist:t.artist()||"Unknown artist",seconds:Math.round(t.duration()||0)});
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
    let (data, response) = try await SpotifyOAuth.network.data(for: request)
    switch (response as? HTTPURLResponse)?.statusCode {
    case 200: return try spotify(data)
    case 204: return []
    case 401: throw Failure.unauthorized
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
      let uri: String?
      let is_playable: Bool?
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
        seconds: item.duration_ms.map { $0 / 1000 }, artwork: artwork,
        spotifyURI: item.is_playable == false ? nil : item.uri)
    }
  }
}
