import Foundation
import Security

protocol SpotifyCredentialStore: Actor {
  func load(client: String) throws -> String?
  func save(_ token: String, client: String) throws
  func remove() throws
}

actor SpotifyKeychain: SpotifyCredentialStore {
  private struct Record: Codable {
    let client: String
    let token: String
  }

  private let service: String
  init(service: String = "com.asalpaudel.MacBookNotch.spotify") {
    self.service = service
  }

  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: "Spotify queue",
    ]
  }

  func load(client: String) throws -> String? {
    var lookup = query
    lookup[kSecReturnData as String] = true
    lookup[kSecMatchLimit as String] = kSecMatchLimitOne
    var value: CFTypeRef?
    let status = SecItemCopyMatching(lookup as CFDictionary, &value)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = value as? Data,
      let record = try? JSONDecoder().decode(Record.self, from: data), !record.token.isEmpty
    else { throw Failure.unavailable }
    return record.client == client ? record.token : nil
  }

  func save(_ token: String, client: String) throws {
    let data = try JSONEncoder().encode(Record(client: client, token: token))
    let update = [kSecValueData as String: data]
    var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound {
      var entry = query
      entry[kSecAttrLabel as String] = "MacBook Notch · Spotify"
      entry[kSecValueData as String] = data
      status = SecItemAdd(entry as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw Failure.unavailable }
  }

  func remove() throws {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.unavailable }
  }

  enum Failure: Error { case unavailable }
}
