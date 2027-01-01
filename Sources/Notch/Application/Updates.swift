import Security
import SwiftUI

struct Release: Decodable {
  struct Asset: Decodable {
    let name: String
    let browser_download_url: URL
  }
  let tag_name: String
  let assets: [Asset]
  static let repository = "asalpaudel/macbook-notch"
  static let page = URL(string: "https://github.com/" + repository + "/releases")!
  static func version(_ raw: String) -> [Int]? {
    let value = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
    let pieces = value.components(separatedBy: ".")
    let numbers = pieces.compactMap(Int.init)
    guard pieces.count == 3, numbers.count == 3, numbers.map(String.init) == pieces,
      numbers.allSatisfy({ $0 >= 0 })
    else { return nil }
    return numbers
  }
  func newer(than current: String) -> Bool {
    guard let a = Self.version(current), let b = Self.version(tag_name) else { return false }
    return a.lexicographicallyPrecedes(b)
  }
  var download: URL? {
    guard let version = Self.version(tag_name) else { return nil }
    let name = "MacBook-Notch-" + version.map(String.init).joined(separator: ".") + ".dmg"
    let path =
      "https://github.com/" + Self.repository + "/releases/download/" + tag_name + "/" + name
    return assets.first { $0.name == name && $0.browser_download_url.absoluteString == path }?
      .browser_download_url
  }
}

enum ReleaseInstaller {
  static func team() -> String? {
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
      let code,
      SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        == errSecSuccess,
      let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
      team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
    else { return nil }
    return team
  }
  static func run(_ file: String, _ args: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: file)
    process.arguments = args
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      throw OperationFailure(
        "Could not verify or install this release. The original app is unchanged.")
    }
  }
  static func prepare(_ release: Release) async throws -> URL {
    guard let team = team(), let url = release.download else {
      throw OperationFailure("Use a Developer ID signed build to install updates.")
    }
    let manager = FileManager.default
    let temp = manager.temporaryDirectory.appending(path: UUID().uuidString)
    try manager.createDirectory(
      at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? manager.removeItem(at: temp) }
    let (file, response) = try await URLSession.shared.download(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw OperationFailure("Could not download the release.")
    }
    let disk = temp.appending(path: "release.dmg")
    let mount = temp.appending(path: "image")
    try manager.moveItem(at: file, to: disk)
    let requirement =
      "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""
    try run("/usr/bin/codesign", ["--verify", "--strict", "-R=" + requirement, disk.path])
    try run(
      "/usr/bin/hdiutil",
      ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, disk.path])
    defer { try? run("/usr/bin/hdiutil", ["detach", mount.path]) }
    let package = mount.appending(path: "MacBook Notch.app")
    let parent = try manager.url(
      for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: Bundle.main.bundleURL,
      create: true)
    let candidate = parent.appending(path: "MacBook Notch.app")
    do {
      guard try package.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
        throw OperationFailure("Invalid app bundle.")
      }
      try manager.copyItem(at: package, to: candidate)
      try run(
        "/usr/bin/codesign",
        [
          "--verify", "--deep", "--strict",
          "-R=" + requirement + " and identifier \"com.asalpaudel.MacBookNotch\"", candidate.path,
        ])
      try run("/usr/sbin/spctl", ["--assess", "--type", "execute", candidate.path])
      guard let bundle = Bundle(url: candidate),
        bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
        Release.version(version) == Release.version(release.tag_name)
      else { throw OperationFailure("Unexpected app version.") }
      return candidate
    } catch {
      try? manager.removeItem(at: parent)
      throw error
    }
  }
}

@Observable final class ReleaseManager {
  static let shared = ReleaseManager()
  var message = ""
  var available: Release?
  var busy = false
  let current =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
  func checkIfDue() {
    let prefs = UserDefaults.standard
    if prefs.bool(forKey: "checkUpdates"),
      Date().timeIntervalSince1970 - prefs.double(forKey: "lastCheck") > 86400
    {
      check()
    }
  }
  func check() {
    guard !busy else { return }
    busy = true
    message = "Checking GitHub…"
    Task { @MainActor in
      defer { busy = false }
      do {
        let url = URL(
          string: "https://api.github.com/repos/" + Release.repository + "/releases/latest")!
        let (data, result) = try await URLSession.shared.data(from: url)
        let status = (result as? HTTPURLResponse)?.statusCode
        guard status == 200 || status == 404 else {
          throw OperationFailure("Could not check GitHub releases.")
        }
        let release = status == 404 ? nil : try JSONDecoder().decode(Release.self, from: data)
        available = release?.newer(than: current) == true ? release : nil
        message =
          available.map { "Version " + $0.tag_name + " is available." }
          ?? (release == nil ? "No published release found." : "You’re up to date.")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastCheck")
        if let available,
          UserDefaults.standard.string(forKey: "notifiedRelease") != available.tag_name
        {
          UserDefaults.standard.set(available.tag_name, forKey: "notifiedRelease")
          (NSApp.delegate as? AppDelegate)?.store.show(
            .init(
              title: "Update available",
              text: "Install " + available.tag_name + " in Settings → Updates.", tab: .today))
        }
      } catch { message = error.localizedDescription }
    }
  }
  private var attempted: String?
  func installIfIdle(_ app: AppDelegate) {
    guard !busy, let release = available, release.download != nil, attempted != release.tag_name,
      app.canAutoInstall, ReleaseInstaller.team() != nil
    else { return }
    attempted = release.tag_name
    install(automatic: true)
  }
  func install(automatic: Bool = false) {
    guard let release = available, !busy else { return }
    busy = true
    message = "Downloading and verifying…"
    Task { @MainActor in
      defer { busy = false }
      do {
        let candidate = try await ReleaseInstaller.prepare(release)
        defer { try? FileManager.default.removeItem(at: candidate.deletingLastPathComponent()) }
        guard let app = NSApp.delegate as? AppDelegate, !app.store.recording.active,
          app.store.jobs.current == nil
        else { throw OperationFailure("Finish recording or transferring files first.") }
        if automatic && !app.canAutoInstall {
          attempted = nil
          message = "Waiting for a quiet moment to update."
          return
        }
        app.store.flush()
        guard !app.store.saveError else {
          throw OperationFailure("Resolve the local save error first.")
        }
        let destination = Bundle.main.bundleURL
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: candidate)
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        _ = try await NSWorkspace.shared.openApplication(at: destination, configuration: config)
        NSApp.terminate(nil)
      } catch { message = error.localizedDescription }
    }
  }
}
struct UpdateControls: View {
  let manager = ReleaseManager.shared
  @AppStorage("autoInstall") var install = false
  @AppStorage("checkUpdates") var automatic = false
  var body: some View {
    Section("GitHub releases") {
      LabeledContent("Installed version", value: manager.current)
      Toggle("Check daily for updates", isOn: $automatic).onChange(of: automatic) { _, _ in
        if !automatic { install = false }
        manager.checkIfDue()
      }
      if automatic && ReleaseInstaller.team() != nil {
        Toggle("Install verified updates and relaunch when idle", isOn: $install)
        Text(
          "Waits for five minutes without keyboard or pointer activity. Timers, open windows and transfers delay installation."
        ).font(.caption).foregroundStyle(.secondary)
      }
      HStack {
        Button("Check now") { manager.check() }.disabled(manager.busy)
        if manager.available?.download != nil && ReleaseInstaller.team() != nil {
          Button("Install and relaunch") { manager.install() }.disabled(manager.busy)
        }
        Link("View releases", destination: Release.page)
      }
      if manager.busy { ProgressView().controlSize(.small) }
      if !manager.message.isEmpty { Text(manager.message) }
      Text(
        "In-app installation requires a signed release from the same developer. For local builds, download a new disk image or rebuild from source."
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
}
