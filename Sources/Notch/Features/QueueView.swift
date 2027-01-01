import SwiftUI

struct QueueView: View {
  let player: Player
  let source: Source
  @State private var tracks = [QueueTrack]()
  @State private var loading = true
  @State private var failure: String?
  @State private var refresh = 0

  var body: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: 7) {
        line(source == .music ? "Next in Playlist" : "Up Next", 14, .semibold)
        if !tracks.isEmpty {
          line(String(tracks.count), 10, .semibold, player.tint)
            .monospacedDigit().padding(.horizontal, 6).frame(height: 16)
            .background(player.tint.opacity(0.15), in: Capsule())
        }
        Spacer()
        if source == .spotify && !player.spotifyLogin.saved {
          chip("Retry saving sign-in", 148, .sun) { Task { await player.spotifyLogin.retrySave() } }
            .help("Session only. Retry saving to your login keychain.")
        }
        if loading {
          ProgressView().controlSize(.small).frame(width: 28, height: 28)
        } else {
          tool("Refresh queue", "arrow.clockwise", 12) { refresh += 1 }
        }
      }.frame(height: 33)
      if tracks.isEmpty {
        VStack(spacing: 8) {
          if !loading {
            glyph(failure == nil ? "music.note.list" : "exclamationmark.circle", 19, .ash)
          }
          line(
            failure ?? (loading ? "Loading queue…" : "Nothing else in the queue"), 12, .medium, .ash
          )
          if failure != nil { chip("Try again", 88, player.tint) { refresh += 1 } }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(tracks.indices, id: \.self) { index in
              QueueRow(track: tracks[index], index: index, tint: player.tint)
            }
          }
        }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
      }
    }.task(id: refresh) {
      loading = true
      failure = nil
      do {
        let items = try await player.upcoming(source)
        try Task.checkCancellation()
        tracks = items
      } catch {
        guard !Task.isCancelled else { return }
        tracks = []
        failure = error.localizedDescription
      }
      loading = false
    }
  }
}

private struct QueueRow: View {
  let track: QueueTrack
  let index: Int
  let tint: Color

  var body: some View {
    HStack(spacing: 10) {
      QueueCover(url: track.artwork, index: index, tint: tint)
      VStack(alignment: .leading, spacing: 2) {
        line(track.title, 13.5, .semibold)
        line(track.artist, 11.5, .regular, .ash)
      }.frame(maxWidth: .infinity, alignment: .leading)
      if let seconds = track.seconds, seconds > 0 {
        line(clock(seconds), 11.5, .medium, .ash).monospacedDigit().fixedSize()
      }
    }
    .padding(.horizontal, 9).frame(height: 44)
    .background(index == 0 ? tint.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 11))
    .accessibilityElement(children: .combine)
    .help(track.title + " · " + track.artist)
  }
}

private struct QueueCover: View {
  let url: URL?
  let index: Int
  let tint: Color
  @State private var image: NSImage?

  var body: some View {
    ZStack {
      if let image {
        Image(nsImage: image).resizable().scaledToFit()
      } else {
        let color = index == 0 ? tint : Color.ash
        color.opacity(0.14)
        line(String(index + 1), 12, .semibold, color).monospacedDigit()
      }
    }
    .frame(width: 32, height: 32)
    .clipShape(RoundedRectangle(cornerRadius: 6))
    .task(id: url) {
      image = nil
      guard let url, let bytes = await PlaybackQueue.cover(url), !Task.isCancelled else { return }
      image = ArtworkColor.thumbnail(bytes)
    }
  }
}

struct SpotifyQueueAccess: View {
  let login: SpotifyLogin
  let tint: Color

  var body: some View {
    VStack(spacing: 7) {
      Divider()
      line("Up Next", 14, .semibold)
      switch login.state {
      case .idle:
        line(
          login.message.isEmpty ? "Connect Spotify to see your queue." : login.message, 12, .medium,
          .ash)
        chip("Sign in with Spotify", 164, tint) { login.connect(login.client) }
      case .locked:
        line("Unlock your login keychain to restore Spotify.", 12, .medium, .ash)
        chip("Retry Keychain", 148, tint) { Task { await login.restore(login.client) } }
      case .waiting:
        line("Finish signing in with Spotify in your browser.", 12, .medium, .ash)
        chip("Cancel", 90, tint) { login.cancel() }
      case .removalFailed:
        line("Unlock Keychain to finish disconnecting.", 12, .medium, .ash)
        chip("Retry disconnect", 148, tint) { Task { await login.disconnect() } }
      case .restoring, .exchanging, .removing, .connected:
        ProgressView().controlSize(.small)
      }
    }
  }
}
