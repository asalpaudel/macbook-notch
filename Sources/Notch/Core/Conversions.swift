import Foundation

enum Conversion {
  private static let dimensions: [String: Dimension] = [
    "mm": UnitLength.millimeters, "cm": UnitLength.centimeters, "m": UnitLength.meters,
    "km": UnitLength.kilometers, "in": UnitLength.inches, "ft": UnitLength.feet,
    "yd": UnitLength.yards, "mi": UnitLength.miles, "miles": UnitLength.miles,
    "g": UnitMass.grams, "kg": UnitMass.kilograms, "lb": UnitMass.pounds,
    "lbs": UnitMass.pounds, "oz": UnitMass.ounces, "mg": UnitMass.milligrams,
    "c": UnitTemperature.celsius, "f": UnitTemperature.fahrenheit, "k": UnitTemperature.kelvin,
    "ml": UnitVolume.milliliters, "l": UnitVolume.liters, "gal": UnitVolume.gallons,
    "s": UnitDuration.seconds, "min": UnitDuration.minutes, "h": UnitDuration.hours,
    "hr": UnitDuration.hours, "mph": UnitSpeed.milesPerHour, "km/h": UnitSpeed.kilometersPerHour,
    "m/s": UnitSpeed.metersPerSecond,
    "kb": UnitInformationStorage.kilobytes, "mb": UnitInformationStorage.megabytes,
    "gb": UnitInformationStorage.gigabytes, "tb": UnitInformationStorage.terabytes,
    "mib": UnitInformationStorage.mebibytes, "gib": UnitInformationStorage.gibibytes,
  ]
  static func evaluate(_ raw: String) -> String? {
    guard raw.utf8.count < 128 else { return nil }
    let query = raw.lowercased().replacingOccurrences(of: "°", with: "").replacingOccurrences(
      of: "→", with: " to ")
    let terms = query.split(whereSeparator: \.isWhitespace)
    guard (3...4).contains(terms.count),
      terms[terms.count - 2] == "to" || terms[terms.count - 2] == "in",
      let dest = terms.last, let target = dimensions[String(dest)]
    else { return nil }
    if terms.count == 4 && (Double(terms[0]) == nil || terms[1].first?.isLetter != true) {
      return nil
    }
    let input = terms.dropLast(2).joined()
    guard let end = input.firstIndex(where: { $0.isLetter }),
      let from = dimensions[String(input[end...])],
      ObjectIdentifier(type(of: from)) == ObjectIdentifier(type(of: target)),
      let number = Double(input[..<end]), number.isFinite
    else { return nil }
    let result: Double
    if from is UnitTemperature {
      let celsius =
        from == UnitTemperature.fahrenheit
        ? (number - 32) * 5 / 9 : from == UnitTemperature.kelvin ? number - 273.15 : number
      result =
        target == UnitTemperature.fahrenheit
        ? celsius * 9 / 5 + 32 : target == UnitTemperature.kelvin ? celsius + 273.15 : celsius
    } else {
      result = target.converter.value(
        fromBaseUnitValue: from.converter.baseUnitValue(fromValue: number))
    }
    guard result.isFinite else { return nil }
    return String(format: "%.9g", from is UnitTemperature && abs(result) < 1e-12 ? 0 : result) + " "
      + target.symbol
  }
}

enum ClipFilter: String, CaseIterable {
  case all = "All"
  case text = "Text"
  case links = "Links"
  case images = "Images"
  func includes(_ clip: Clip, query: String, pinned: Bool) -> Bool {
    if pinned && !clip.pinned { return false }
    switch self {
    case .all: break
    case .text: guard clip.text != nil && !clip.isLink else { return false }
    case .links: guard clip.isLink else { return false }
    case .images: guard clip.image != nil else { return false }
    }
    return query.split(whereSeparator: \.isWhitespace).allSatisfy { token in
      clip.searchable.localizedStandardContains(String(token))
    }
  }
}
extension Clip {
  var isLink: Bool {
    guard let text, text.utf8.count < 8192, !text.contains(where: \.isWhitespace),
      let url = URL(string: text), ["https", "http"].contains(url.scheme?.lowercased() ?? "")
    else { return false }
    return url.host != nil
  }
  var searchable: String { text ?? ("Image " + (recognized ?? "")) }
}
