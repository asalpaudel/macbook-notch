import CryptoKit
import Network
import SwiftUI

enum MusicHTTP {
  private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
      _ session: URLSession, task: URLSessionTask,
      willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
      completionHandler: @escaping (URLRequest?) -> Void
    ) {
      completionHandler(nil)
    }
  }
  static func session() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.httpMaximumConnectionsPerHost = 3
    config.timeoutIntervalForRequest = 12
    return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }
}

enum SpotifyOAuth {
  static let network = MusicHTTP.session()
  enum Failure: Error { case invalidGrant }
  static let redirect = "http://127.0.0.1:43821/callback"
  static func encode(_ bytes: Data) -> String {
    bytes.base64EncodedString().replacingOccurrences(of: "/", with: "_").replacingOccurrences(
      of: "+", with: "-"
    ).replacingOccurrences(of: "=", with: "")
  }
  static func nonce() -> String {
    encode(Data((0..<48).map { _ in UInt8.random(in: 0...255) }))
  }
  static func authorization(client: String, verifier: String, state: String) -> URL? {
    var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
    let challenge = encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    url.queryItems = [
      "response_type": "code", "client_id": client, "redirect_uri": redirect,
      "scope": "user-read-playback-state", "state": state, "code_challenge_method": "S256",
      "code_challenge": challenge,
    ].map { URLQueryItem(name: $0.key, value: $0.value) }
    return url.url
  }
  static func callback(_ request: String, state: String) -> String? {
    let parts = request.components(separatedBy: "\r\n")
    guard let line = parts.first, line.hasPrefix("GET /callback?"),
      let path = line.split(separator: " ").dropFirst().first,
      let items = URLComponents(string: String(path))?.queryItems,
      items.first(where: { $0.name == "state" })?.value == state
    else { return nil }
    return items.first(where: { $0.name == "code" })?.value ?? ""
  }
  struct Tokens: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int
  }
  static func exchange(_ fields: [String: String]) async throws -> Tokens {
    var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var form = URLComponents()
    form.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
    request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(
      using: .utf8)
    let (data, response) = try await network.data(for: request)
    return try decode(data, status: (response as? HTTPURLResponse)?.statusCode)
  }
  static func decode(_ data: Data, status: Int?) throws -> Tokens {
    struct Problem: Decodable { let error: String }
    if status == 400,
      (try? JSONDecoder().decode(Problem.self, from: data))?.error == "invalid_grant"
    {
      throw Failure.invalidGrant
    }
    guard status == 200, let tokens = try? JSONDecoder().decode(Tokens.self, from: data),
      !tokens.access_token.isEmpty, tokens.expires_in > 0
    else {
      throw OperationFailure(
        "Spotify couldn’t authorize the request. Check your connection or app settings.")
    }
    return tokens
  }
}

@Observable final class SpotifyLogin {
  enum State {
    case idle, restoring, locked, waiting, exchanging, connected, removing, removalFailed
  }
  typealias Exchange = ([String: String]) async throws -> SpotifyOAuth.Tokens
  private let vault: any SpotifyCredentialStore
  private let exchange: Exchange
  private(set) var state = State.idle
  var connected: Bool { state == .connected }
  private(set) var message = ""
  @ObservationIgnored private var listener: NWListener?
  private(set) var client = ""
  private(set) var saved = false
  var configured: Bool { !client.isEmpty }

  @MainActor func configure(_ id: String) {
    guard state == .idle || state == .locked else { return }
    client = id.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  @ObservationIgnored private var access = ""
  @ObservationIgnored private var renewal: String?
  @ObservationIgnored private var expiry = Date.distantPast
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var refreshing: Task<String, Error>?

  init(
    vault: any SpotifyCredentialStore = SpotifyKeychain(),
    exchange: @escaping Exchange = SpotifyOAuth.exchange
  ) {
    self.vault = vault
    self.exchange = exchange
  }

  @MainActor func restore(_ id: String) async {
    guard state == .idle || state == .locked else { return }
    configure(id)
    guard configured else { return }
    state = .restoring
    message = ""
    let version = generation
    do {
      let token = try await vault.load(client: client)
      guard version == generation else { return }
      guard let token else {
        state = .idle
        return
      }
      saved = true
      renewal = token
      state = .connected
    } catch {
      guard version == generation else { return }
      state = .locked
      message = "Couldn’t read the saved sign-in. Unlock your login keychain and retry."
    }
  }

  @MainActor func cancel() {
    generation += 1
    listener?.cancel()
    listener = nil
    refreshing?.cancel()
    refreshing = nil
    saved = false
    access = ""
    expiry = .distantPast
    renewal = nil
    state = .idle
    message = ""
  }

  @MainActor func disconnect() async {
    guard state != .removing else { return }
    cancel()
    state = .removing
    do {
      try await vault.remove()
      state = .idle
    } catch {
      state = .removalFailed
      message = "Keychain couldn’t remove the saved sign-in. Unlock it and retry before quitting."
    }
  }

  @MainActor func connect(_ id: String) {
    guard state == .idle else { return }
    cancel()
    let verifier = SpotifyOAuth.nonce()
    let oauthState = SpotifyOAuth.nonce()
    let version = generation
    configure(id)
    guard configured,
      let url = SpotifyOAuth.authorization(client: client, verifier: verifier, state: oauthState)
    else { return }
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 43821)
    do {
      let server = try NWListener(using: params)
      listener = server
      state = .waiting
      server.stateUpdateHandler = { [weak self] status in
        Task { @MainActor in
          guard let self, self.generation == version, self.state == .waiting else { return }
          switch status {
          case .ready: NSWorkspace.shared.open(url)
          case .failed:
            self.cancel()
            self.message = "Could not open the local sign-in callback."
          default: break
          }
        }
      }
      let receive: @MainActor @Sendable (NWConnection, Data?) -> Void = {
        [weak self] connection, data in
        guard let self, self.generation == version, self.state == .waiting, let data,
          let code = SpotifyOAuth.callback(String(decoding: data, as: UTF8.self), state: oauthState)
        else {
          connection.cancel()
          return
        }
        func reply(_ status: String) {
          let header =
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
          connection.send(
            content: Data((header + status).utf8),
            completion: .contentProcessed { _ in connection.cancel() })
        }
        self.listener?.cancel()
        self.listener = nil
        self.state = .exchanging
        guard !code.isEmpty else {
          self.cancel()
          self.message = "Sign-in cancelled."
          reply(self.message)
          return
        }
        Task { @MainActor in
          guard self.generation == version else { return }
          await self.finishSignIn(client: self.client, code: code, verifier: verifier)
          if self.connected && self.saved {
            reply(
              "Spotify is connected. MacBook Notch verified your sign-in in Keychain. You can close this tab."
            )
          } else if self.connected {
            reply(
              "Connected for this session only. In MacBook Notch, open Settings > Music and retry saving to Keychain before quitting."
            )
          } else {
            reply("Spotify sign-in did not finish. Open MacBook Notch > Settings > Music to retry.")
          }
        }
      }
      server.newConnectionHandler = { connection in
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { connection.cancel() }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
          Task { @MainActor in receive(connection, data) }
        }
      }
      server.start(queue: .main)
      DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
        if let self, self.generation == version, self.state == .waiting {
          self.cancel()
          self.message = "Sign-in timed out."
        }
      }
    } catch { message = error.localizedDescription }
  }
  @MainActor func finishSignIn(client: String, code: String, verifier: String) async {
    guard state == .exchanging || state == .idle else { return }
    state = .exchanging
    self.client = client
    let version = generation
    do {
      let tokens = try await exchange([
        "grant_type": "authorization_code", "code": code, "code_verifier": verifier,
        "redirect_uri": SpotifyOAuth.redirect, "client_id": client,
      ])
      try await accept(tokens, version: version)
      state = .connected
    } catch {
      guard version == generation else { return }
      cancel()
      message = "Couldn’t sign in. Check your connection, client ID and redirect URI."
    }
  }

  @MainActor private func accept(_ tokens: SpotifyOAuth.Tokens, version: Int) async throws {
    guard generation == version else { throw CancellationError() }
    if let next = tokens.refresh_token?.nonempty {
      renewal = next
      saved = false
      await persist(next, version: version)
      guard generation == version else { throw CancellationError() }
    }
    guard renewal != nil else { throw OperationFailure("Spotify didn’t return a refresh token.") }
    access = tokens.access_token
    expiry = Date().addingTimeInterval(Double(tokens.expires_in) - 60)
  }

  @MainActor private func persist(_ token: String, version: Int) async {
    do {
      try await vault.save(token, client: client)
      guard generation == version, renewal == token else { return }
      let stored = try await vault.load(client: client)
      guard generation == version, renewal == token else { return }
      saved = stored == token
    } catch {
      guard generation == version, renewal == token else { return }
      saved = false
    }
    message =
      saved ? "" : "Session only. Unlock your login keychain and retry saving before quitting."
  }

  @MainActor func retrySave() async {
    guard connected, !saved, let renewal else { return }
    await persist(renewal, version: generation)
  }

  @MainActor func token(rejected: String? = nil) async throws -> String {
    guard connected, let renewal else {
      throw OperationFailure("Sign in to Spotify in Settings → Music.")
    }
    if let refreshing { return try await refreshing.value }
    if !access.isEmpty, access != rejected, expiry > Date() { return access }
    let version = generation
    let task = Task { @MainActor () throws -> String in
      defer { if self.generation == version { self.refreshing = nil } }
      try Task.checkCancellation()
      do {
        let tokens = try await self.exchange([
          "grant_type": "refresh_token", "refresh_token": renewal, "client_id": self.client,
        ])
        try await self.accept(tokens, version: version)
        return self.access
      } catch SpotifyOAuth.Failure.invalidGrant {
        guard self.generation == version else { throw CancellationError() }
        await self.disconnect()
        if self.state == .idle {
          self.message = "Spotify access expired or was revoked. Sign in again."
        }
        throw OperationFailure("Sign in again in Settings → Music.")
      }
    }
    refreshing = task
    return try await task.value
  }
}

struct SpotifySettings: View {
  let login: SpotifyLogin
  let advanced: Bool
  @AppStorage("spotifyClient") private var client = ""
  @State private var editingID = false
  private var configured: Bool { !client.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  var body: some View {
    if advanced {
      Section("Spotify developer setup") {
        Text(
          "Optional. Connect your own Spotify app to see Up Next. Desktop playback works without setup."
        )
        .font(.callout).foregroundStyle(.secondary)
        Link(
          "Open Spotify Developer Dashboard",
          destination: URL(string: "https://developer.spotify.com/dashboard")!)
        LabeledContent("Redirect URI") {
          Text(SpotifyOAuth.redirect).font(.system(.caption, design: .monospaced)).textSelection(
            .enabled)
          Button {
            let board = NSPasteboard.general
            board.clearContents()
            board.setString(SpotifyOAuth.redirect, forType: .string)
          } label: {
            Image(systemName: "doc.on.doc")
          }.help("Copy redirect URI").accessibilityLabel("Copy redirect URI")
        }
        if configured && !editingID {
          LabeledContent("Client ID") {
            Text("Saved").foregroundStyle(.secondary)
            Button("Edit") { editingID = true }.disabled(login.state != .idle)
          }
        } else {
          TextField(
            "Client ID",
            text: Binding(
              get: { client },
              set: {
                editingID = true
                client = $0
              }), prompt: Text("Paste your public client ID")
          )
          .onChange(of: client) { _, id in login.configure(id) }
          .onSubmit { editingID = false }
          .disabled(login.state != .idle)
        }
        Text("Saved on this Mac. Never paste a client secret.").font(.caption).foregroundStyle(
          .secondary)
      }
    }
    if configured || login.state != .idle {
      Section("Spotify queue") {
        switch login.state {
        case .connected:
          LabeledContent("Up Next") {
            if login.saved {
              Label("Saved in Keychain", systemImage: "checkmark.circle.fill").foregroundStyle(
                .green)
            } else {
              Button("Retry saving to Keychain") { Task { await login.retrySave() } }
            }
          }
          Button("Disconnect Spotify") { Task { await login.disconnect() } }
        case .removalFailed:
          Button("Retry removing saved sign-in") { Task { await login.disconnect() } }
        case .locked:
          Button("Retry Keychain access") { Task { await login.restore(client) } }
          Button("Forget saved sign-in") { Task { await login.disconnect() } }
        case .waiting:
          Button("Cancel sign-in") { login.cancel() }
        case .idle:
          Button("Sign in with Spotify") {
            editingID = false
            login.connect(client)
          }
        case .restoring, .exchanging, .removing:
          ProgressView().controlSize(.small)
        }
        if !login.message.isEmpty {
          Text(login.message).font(.caption)
        } else {
          Text(
            "MacBook Notch saves the Spotify refresh token in your login keychain. Disconnect to remove it."
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }
}
