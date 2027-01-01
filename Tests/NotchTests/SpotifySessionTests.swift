import Foundation
import Testing

@testable import Notch

private actor TestVault: SpotifyCredentialStore {
  var stored: String?
  private var locked = false
  func lock(_ value: Bool) { locked = value }
  func load(client: String) throws -> String? {
    guard !locked else { throw SpotifyKeychain.Failure.unavailable }
    return stored
  }
  func save(_ token: String, client: String) throws {
    guard !locked else { throw SpotifyKeychain.Failure.unavailable }
    stored = token
  }
  func remove() throws {
    guard !locked else { throw SpotifyKeychain.Failure.unavailable }
    stored = nil
  }
}

private actor TestExchange {
  var count = 0
  private var gate: CheckedContinuation<Void, Never>?
  func reply(_ form: [String: String], wait: Bool = false) async throws -> SpotifyOAuth.Tokens {
    count += 1
    if wait { await withCheckedContinuation { gate = $0 } }
    guard form["client_id"] == "fixture", form["client_secret"] == nil else {
      throw SpotifyOAuth.Failure.invalidGrant
    }
    if form["grant_type"] == "authorization_code" {
      return .init(access_token: "first", refresh_token: "saved", expires_in: 3600)
    }
    guard form["grant_type"] == "refresh_token", let current = form["refresh_token"] else {
      throw SpotifyOAuth.Failure.invalidGrant
    }
    return .init(
      access_token: "next", refresh_token: current == "saved" ? "rotated" : nil, expires_in: 3600)
  }
  func resume() {
    gate?.resume()
    gate = nil
  }
}

@MainActor struct SpotifySessionTests {
  @Test func queueShowsRecoveryOnlyForConfiguredSpotify() async {
    let vault = TestVault()
    let login = SpotifyLogin(vault: vault)
    let player = Player(spotifyLogin: login)
    player.source = .spotify
    await login.restore("  ")
    #expect(player.queueSource == nil)
    await login.restore("fixture")
    #expect(player.queueSource == .spotify)
    #expect(!login.connected)
    #expect(!login.saved)
    await vault.lock(true)
    await login.restore("fixture")
    #expect(login.state == .locked)
    #expect(player.queueSource == .spotify)
    await vault.lock(false)
    try? await vault.save("saved", client: "fixture")
    await login.restore("fixture")
    #expect(login.saved)
    #expect(login.connected)
    await login.disconnect()
    #expect(!login.saved)
    login.configure("")
    #expect(player.queueSource == nil)
  }

  @Test func queueAfterRelaunchRefreshesWithoutSignIn() async throws {
    let vault = TestVault()
    let endpoint = TestExchange()
    let first = SpotifyLogin(vault: vault) { try await endpoint.reply($0) }
    await first.finishSignIn(client: "fixture", code: "test", verifier: "example")
    #expect(first.saved)
    let next = SpotifyLogin(vault: vault) { try await endpoint.reply($0) }
    let player = Player(spotifyLogin: next)
    player.source = .spotify
    player.loadQueue = { source, access in
      #expect(source == .spotify)
      #expect(access == "next")
      return [QueueTrack(title: "Fixture", artist: "Music", seconds: 90)]
    }
    await next.restore("fixture")
    let source = try #require(player.queueSource)
    let queue = try await player.upcoming(source)
    #expect(queue.count == 1)
    #expect(next.saved)
    #expect(await endpoint.count == 2)
  }

  @Test func queueRetriesOnlyOnceOnUnauthorized() async throws {
    let vault = TestVault()
    let endpoint = TestExchange()
    let login = SpotifyLogin(vault: vault) { try await endpoint.reply($0) }
    let player = Player(spotifyLogin: login)
    await login.finishSignIn(client: "fixture", code: "test", verifier: "example")
    player.loadQueue = { _, access in
      if access == "first" { throw PlaybackQueue.Failure.unauthorized }
      return [QueueTrack(title: "Fixture", artist: "Music", seconds: 120)]
    }
    let tracks = try await player.upcoming(.spotify)
    #expect(tracks.count == 1)
    #expect(await endpoint.count == 2)
    player.loadQueue = { _, _ in throw PlaybackQueue.Failure.unauthorized }
    await #expect(throws: OperationFailure.self) { try await player.upcoming(.spotify) }
    #expect(await endpoint.count == 3)
    #expect(login.connected)
  }

  @Test func failedSaveWarnsAndKeepsCredentialsInMemory() async throws {
    let vault = TestVault()
    await vault.lock(true)
    let endpoint = TestExchange()
    let login = SpotifyLogin(vault: vault) { try await endpoint.reply($0) }
    await login.finishSignIn(client: "fixture", code: "test", verifier: "example")
    #expect(login.connected)
    #expect(!login.message.isEmpty)
    #expect(try await login.token() == "first")
    #expect(await vault.stored == nil)
    #expect(!login.saved)
    await vault.lock(false)
    await login.retrySave()
    #expect(login.saved)
    #expect(await vault.stored == "saved")
    #expect(await endpoint.count == 1)
  }

  @Test func relaunchAndRotation() async throws {
    let vault = TestVault()
    let endpoint = TestExchange()
    let initial = SpotifyLogin(vault: vault) { try await endpoint.reply($0) }
    await initial.finishSignIn(client: "fixture", code: "test", verifier: "example")
    #expect(initial.connected)
    #expect(try await initial.token() == "first")
    #expect(await vault.stored == "saved")

    let relaunched = SpotifyLogin(vault: vault) { try await endpoint.reply($0) }
    await relaunched.restore(" fixture ")
    #expect(relaunched.connected)
    #expect(await endpoint.count == 1)
    #expect(try await relaunched.token() == "next")
    #expect(await vault.stored == "rotated")
    #expect(try await relaunched.token(rejected: "first") == "next")
    #expect(await endpoint.count == 2)
    #expect(try await relaunched.token(rejected: "next") == "next")
    #expect(await endpoint.count == 3)
    #expect(await vault.stored == "rotated")
    await relaunched.disconnect()
    #expect(await vault.stored == nil)
    await relaunched.restore("fixture")
    #expect(!relaunched.connected)
  }

  @Test func offlinePreservesSessionAndRevocationClearsIt() async throws {
    let vault = TestVault()
    try await vault.save("saved", client: "fixture")
    let offline = SpotifyLogin(vault: vault) { _ in throw URLError(.notConnectedToInternet) }
    await offline.restore("fixture")
    await #expect(throws: URLError.self) { try await offline.token() }
    #expect(offline.connected)
    #expect(await vault.stored == "saved")
    let revoked = SpotifyLogin(vault: vault) { _ in
      try SpotifyOAuth.decode(Data("{\"error\":\"invalid_grant\"}".utf8), status: 400)
    }
    await revoked.restore("fixture")
    await #expect(throws: OperationFailure.self) { try await revoked.token() }
    #expect(!revoked.connected)
    #expect(await vault.stored == nil)
  }

  @Test func keychainErrorsAreRecoverable() async throws {
    let vault = TestVault()
    try await vault.save("saved", client: "fixture")
    let login = SpotifyLogin(vault: vault)
    await vault.lock(true)
    await login.restore("fixture")
    #expect(login.state == .locked)
    await vault.lock(false)
    await login.restore("fixture")
    #expect(login.connected)
    await vault.lock(true)
    await login.disconnect()
    #expect(login.state == .removalFailed)
    #expect(!login.connected)
    await vault.lock(false)
    await login.disconnect()
    #expect(login.state == .idle)
    #expect(await vault.stored == nil)
  }

  @Test func disconnectDuringRefresh() async throws {
    let vault = TestVault()
    try await vault.save("saved", client: "fixture")
    let endpoint = TestExchange()
    let login = SpotifyLogin(vault: vault) { try await endpoint.reply($0, wait: true) }
    await login.restore("fixture")
    let pending = Task { try await login.token() }
    while await endpoint.count == 0 { await Task.yield() }
    await login.disconnect()
    await endpoint.resume()
    await #expect(throws: CancellationError.self) { try await pending.value }
    #expect(await vault.stored == nil)
    #expect(!login.connected)
  }

  @Test func concurrentRequestsShareRefresh() async throws {
    let vault = TestVault()
    try await vault.save("saved", client: "fixture")
    let endpoint = TestExchange()
    let login = SpotifyLogin(vault: vault) { try await endpoint.reply($0, wait: true) }
    await login.restore("fixture")
    let first = Task { try await login.token() }
    while await endpoint.count == 0 { await Task.yield() }
    let second = Task { try await login.token() }
    await Task.yield()
    await endpoint.resume()
    #expect(try await first.value == "next")
    #expect(try await second.value == "next")
    #expect(await endpoint.count == 1)
  }
}
