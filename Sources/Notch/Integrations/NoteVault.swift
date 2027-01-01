import CryptoKit
import LocalAuthentication
import SwiftUI

enum NoteCipher {
  static func seal(_ note: Note, with key: SymmetricKey) throws -> Note {
    var locked = note
    locked.title = ""
    locked.body = ""
    let payload = try JSONEncoder().encode(note)
    let box = try AES.GCM.seal(payload, using: key, authenticating: Data(note.id.uuidString.utf8))
    guard let bytes = box.combined else { throw OperationFailure("Cannot protect this note.") }
    locked.sealed = bytes
    return locked
  }
  static func open(_ note: Note, with key: SymmetricKey) throws -> Note {
    let box = try AES.GCM.SealedBox(combined: note.sealed ?? Data())
    let payload = try AES.GCM.open(box, using: key, authenticating: Data(note.id.uuidString.utf8))
    return try JSONDecoder().decode(Note.self, from: payload)
  }
  private static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "com.asalpaudel.MacBookNotch.notes",
    kSecAttrAccount as String: "Notes encryption key",
  ]
  static func key(create: Bool) throws -> SymmetricKey {
    var result: CFTypeRef?
    var lookup = query
    lookup[kSecReturnData as String] = true
    let status = SecItemCopyMatching(lookup as CFDictionary, &result)
    if status == errSecSuccess, let bytes = result as? Data, bytes.count == 32 {
      return SymmetricKey(data: bytes)
    }
    if create, status == errSecItemNotFound {
      let key = SymmetricKey(size: .bits256)
      var entry = query
      entry[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
      if SecItemAdd(entry as CFDictionary, nil) == errSecSuccess {
        return try self.key(create: false)
      }
    }
    throw OperationFailure("The encryption key is unavailable. Check your login keychain.")
  }
}

@Observable final class NoteVault {
  private(set) var unlocked: Note?
  @ObservationIgnored private var key: SymmetricKey?
  @ObservationIgnored private var authentication: LAContext?
  func clear() {
    authentication?.invalidate()
    authentication = nil
    unlocked = nil
    key = nil
  }
  func authenticate(_ note: Note, session: Session) {
    let context = LAContext()
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
      context.biometryType == .touchID
    else {
      session.noteError("Set up Touch ID on this Mac first.")
      return
    }
    authentication = context
    session.inDialog = true
    context.evaluatePolicy(
      .deviceOwnerAuthenticationWithBiometrics,
      localizedReason: note.sealed == nil ? "Protect this note" : "Open this protected note"
    ) { ok, error in
      DispatchQueue.main.async {
        session.inDialog = false
        guard ok, self.authentication === context, session.opened, session.tab == .notes,
          let index = session.store.data.notes.firstIndex(where: { $0.id == note.id })
        else { return }
        do {
          let current = session.store.data.notes[index]
          let secret = try NoteCipher.key(create: current.sealed == nil)
          if current.sealed == nil {
            let wrapped = try NoteCipher.seal(current, with: secret)
            session.stickies.dismiss(current.id)
            session.store.data.notes[index] = wrapped
            session.store.flush()
            session.noteID = nil
            session.editing = false
            if session.store.saveError {
              session.noteError("Save failed. The previous copy on disk may still be readable.")
            }
          } else {
            let decoded = try NoteCipher.open(current, with: secret)
            session.noteID = current.id
            self.key = secret
            self.unlocked = decoded
          }
        } catch { session.noteError(error.localizedDescription) }
      }
    }
  }
  func binding(_ note: Note, store: Store) -> Binding<Note> {
    Binding(
      get: { self.unlocked ?? Note() },
      set: { value in
        guard let key = self.key, self.unlocked?.id == value.id, value.id == note.id,
          let i = store.data.notes.firstIndex(where: { $0.id == value.id })
        else { return }
        do {
          store.data.notes[i] = try NoteCipher.seal(value, with: key)
          self.unlocked = value
        } catch { store.saveError = true }
      })
  }
  func removeProtection(_ store: Store) {
    guard let unlocked, let i = store.data.notes.firstIndex(where: { $0.id == unlocked.id }) else {
      return
    }
    store.data.notes[i] = unlocked
    clear()
    store.flush()
  }
}
