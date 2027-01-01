import CryptoKit
import Network
import SwiftUI

enum SpotifyOAuth {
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
    let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw OperationFailure("Spotify rejected the sign-in. Check the client ID and redirect URI.")
    }
    return try JSONDecoder().decode(Tokens.self, from: data)
  }
}

@Observable final class SpotifyLogin {
  private(set) var connected = false
  private(set) var waiting = false
  var message = ""
  @ObservationIgnored private var listener: NWListener?
  @ObservationIgnored private var client = ""
  @ObservationIgnored private var access = ""
  @ObservationIgnored private var renewal: String?
  @ObservationIgnored private var expiry = Date.distantPast
  @ObservationIgnored private var generation = 0
  func disconnect() {
    generation += 1
    listener?.cancel()
    listener = nil
    waiting = false
    client = ""
    access = ""
    renewal = nil
    connected = false
    message = ""
  }
  func connect(_ id: String) {
    disconnect()
    let verifier = SpotifyOAuth.nonce()
    let state = SpotifyOAuth.nonce()
    let version = generation
    client = id.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !client.isEmpty,
      let url = SpotifyOAuth.authorization(client: client, verifier: verifier, state: state)
    else { return }
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 43821)
    do {
      let server = try NWListener(using: params)
      listener = server
      waiting = true
      server.stateUpdateHandler = { [weak self] status in
        guard let self, self.generation == version else { return }
        switch status {
        case .ready: NSWorkspace.shared.open(url)
        case .failed:
          self.disconnect()
          self.message = "Could not open the local sign-in callback."
        default: break
        }
      }
      server.newConnectionHandler = { [weak self] connection in
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { connection.cancel() }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
          guard let self, self.generation == version, self.waiting, let data,
            let code = SpotifyOAuth.callback(String(decoding: data, as: UTF8.self), state: state)
          else {
            connection.cancel()
            return
          }
          let reply =
            "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nConnection: close\r\n\r\nReturn to MacBook Notch to see sign-in status."
          connection.send(
            content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
          self.listener?.cancel()
          self.listener = nil
          self.waiting = false
          guard !code.isEmpty else {
            self.message = "Sign-in cancelled."
            return
          }
          self.message = "Connecting…"
          Task { @MainActor in
            do {
              try await self.request(
                [
                  "grant_type": "authorization_code", "code": code, "code_verifier": verifier,
                  "redirect_uri": SpotifyOAuth.redirect,
                ], version: version)
            } catch { if self.generation == version { self.message = error.localizedDescription } }
          }
        }
      }
      server.start(queue: .main)
      DispatchQueue.main.asyncAfter(deadline: .now() + 180) { [weak self] in
        if let self, self.generation == version, self.waiting {
          self.disconnect()
          self.message = "Sign-in timed out."
        }
      }
    } catch { message = error.localizedDescription }
  }
  @MainActor private func request(_ fields: [String: String], version: Int) async throws {
    var form = fields
    form["client_id"] = client
    let tokens = try await SpotifyOAuth.exchange(form)
    guard generation == version else { throw CancellationError() }
    access = tokens.access_token
    renewal = tokens.refresh_token ?? renewal
    expiry = Date().addingTimeInterval(TimeInterval(tokens.expires_in - 60))
    connected = true
    message = ""
  }
  @MainActor func token() async throws -> String {
    if connected, expiry < Date() {
      guard let renewal else { throw OperationFailure("Sign into Spotify again.") }
      try await request(
        ["grant_type": "refresh_token", "refresh_token": renewal], version: generation)
    }
    return access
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
            Button("Edit") { editingID = true }.disabled(login.waiting || login.connected)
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
          .onSubmit { editingID = false }
          .disabled(login.waiting || login.connected)
        }
        Text("Saved on this Mac. Never paste a client secret.").font(.caption).foregroundStyle(
          .secondary)
      }
    }
    if configured || login.connected || login.waiting {
      Section("Spotify queue") {
        if login.connected {
          LabeledContent("Up Next") {
            Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
          }
          Button("Disconnect Spotify") { login.disconnect() }
        } else {
          Button(login.waiting ? "Cancel" : "Sign in with Spotify") {
            editingID = false
            if login.waiting { login.disconnect() } else { login.connect(client) }
          }
        }
        if !login.message.isEmpty { Text(login.message).font(.caption) }
        Text("Sign-in lasts until you quit MacBook Notch.").font(.caption).foregroundStyle(
          .secondary)
      }
    }
  }
}
