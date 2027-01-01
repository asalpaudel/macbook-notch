import Foundation

struct Countdown: Identifiable, Codable {
  var id = UUID()
  var name: String
  var end: Date
  var paused: TimeInterval?
  func remaining(_ now: Date) -> Int { max(0, Int(ceil(paused ?? end.timeIntervalSince(now)))) }
  mutating func toggle(_ now: Date) {
    if let paused {
      end = now.addingTimeInterval(paused)
      self.paused = nil
    } else {
      paused = max(0, end.timeIntervalSince(now))
    }
  }
}
extension Store {
  var timers: [Countdown] { data.timers ?? [] }
  func expire(_ now: Date) {
    let due = timers.filter { $0.paused == nil && $0.end <= now }
    guard let first = due.first else { return }
    data.timers?.removeAll { $0.paused == nil && $0.end <= now }
    show(
      .init(
        title: due.count == 1 ? first.name : "\(due.count) timers", text: "Time’s up", tab: .today))
  }
}

struct Calculation {
  private var input: ArraySlice<Character>
  private init(_ raw: String) { input = ArraySlice(raw.filter { !$0.isWhitespace }) }
  static func evaluate(_ raw: String) -> String? {
    guard raw.count <= 128, raw.contains(where: { $0.isNumber }) else { return nil }
    var parser = Self(raw)
    guard let value = parser.expression(), parser.input.isEmpty, value.isFinite else { return nil }
    return String(format: "%.12g", value)
  }
  private mutating func take(_ c: Character) -> Bool {
    guard input.first == c else { return false }
    input = input.dropFirst()
    return true
  }
  private mutating func expression() -> Double? {
    guard var value = term() else { return nil }
    while let op = input.first, "+-−".contains(op) {
      input = input.dropFirst()
      guard let other = term() else { return nil }
      value += op == "+" ? other : -other
    }
    return value
  }
  private mutating func term() -> Double? {
    guard var value = atom() else { return nil }
    while let op = input.first, "*/×÷".contains(op) {
      input = input.dropFirst()
      guard let other = atom() else { return nil }
      if op == "*" || op == "×" {
        value *= other
      } else {
        guard other != 0 else { return nil }
        value /= other
      }
    }
    return value
  }
  private mutating func atom() -> Double? {
    let negative = take("-") || take("−")
    let value: Double
    if take("(") {
      guard let group = expression(), take(")") else { return nil }
      value = group
    } else {
      let number = input.prefix { $0.isNumber || $0 == "." }
      guard let n = Double(String(number)) else { return nil }
      input = input.dropFirst(number.count)
      value = n
    }
    return (negative ? -value : value) / (take("%") ? 100 : 1)
  }
}
