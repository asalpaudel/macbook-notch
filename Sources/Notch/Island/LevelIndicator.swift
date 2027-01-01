import SwiftUI

struct LevelIndicator: View {
  let reading: LevelReading
  let height: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduced

  private var icon: String {
    if reading.kind == .brightness { return "sun.max.fill" }
    if reading.muted || reading.percent == 0 { return "speaker.slash.fill" }
    return "speaker.wave.\(min(3, (reading.percent + 32) / 33)).fill"
  }

  var body: some View {
    Wings(height: height) {
      HStack(spacing: 4) {
        glyph(icon, 15)
          .frame(width: 23)
          .contentTransition(.symbolEffect(.replace))
        line("\(reading.percent)%", 12, .semibold)
          .monospacedDigit()
          .contentTransition(.numericText(value: Double(reading.percent)))
      }
    } right: {
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule().fill(.white.opacity(0.23))
          Capsule().fill(.white)
            .frame(width: proxy.size.width * CGFloat(reading.muted ? 0 : reading.value))
        }
      }
      .frame(width: 66, height: 5)
    }
    .background(.black)
    .animation(reduced ? nil : .smooth(duration: 0.14), value: reading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(reading.kind == .brightness ? "Brightness" : "Volume")
    .accessibilityValue(reading.muted ? "Muted" : "\(reading.percent)%")
  }
}

struct LevelPreferences: View {
  let keys: LevelKeys
  @AppStorage("notchLevelKeys") private var enabled = false

  var body: some View {
    Section("Keyboard indicators") {
      Toggle("Show volume and brightness in the notch", isOn: $enabled)
        .onChange(of: enabled) { _, on in keys.configure(on) }
      if enabled {
        LabeledContent("Media keys") {
          Text(
            keys.status == .permission ? ControlPermission.name + " needed" : keys.status.rawValue
          )
          .foregroundStyle(.secondary)
          if keys.status == .permission && !ControlPermission.broad {
            Button("Open Accessibility") {
              keys.requestAccess()
              ControlPermission.openSettings()
            }
          } else if keys.status != .active {
            Button("Retry") { keys.configure(true) }
          }
        }
      }
      if ControlPermission.broad {
        Text(
          "Replacing system indicators requires System & App Protection Override. This can give the app control of your Mac and access to all data and keystrokes. Leave this off to use macOS indicators."
        )
        .font(.caption).foregroundStyle(.secondary)
        if enabled || AXIsProcessTrusted() {
          Text(
            "Turning this off stops key handling. To revoke access, remove MacBook Notch in System Settings → Privacy & Security → System & App Protection Override."
          )
          .font(.caption).foregroundStyle(.secondary)
        }
      } else {
        Text(
          "Uses Accessibility for volume, mute and built-in display brightness keys. macOS handles unsupported devices and shortcuts."
        )
        .font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}
