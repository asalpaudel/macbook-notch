import EventKit
import Observation

@Observable final class Agenda {
  var meeting: Meeting?
  var calendarMessage = "Connect Calendar"
  @ObservationIgnored private let calendar = EKEventStore()
  func refreshCalendar(request: Bool = false) {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
      meeting = nil
      if request {
        calendar.requestFullAccessToEvents { ok, _ in
          DispatchQueue.main.async {
            if ok {
              UserDefaults.standard.set(true, forKey: "calendar")
              self.refreshCalendar()
            } else {
              self.calendarMessage = "Allow access in System Settings"
            }
          }
        }
      }
      return
    }
    guard request || UserDefaults.standard.bool(forKey: "calendar") else { return }
    UserDefaults.standard.set(true, forKey: "calendar")
    let now = Date()
    let end =
      Calendar.current.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(86400)
    let filter = calendar.predicateForEvents(withStart: now, end: end, calendars: nil)
    calendarMessage = "No upcoming meetings today"
    guard
      let event = calendar.events(matching: filter).filter({
        !$0.isAllDay && $0.status != .canceled
      }).min(by: { $0.startDate < $1.startDate })
    else {
      meeting = nil
      return
    }
    let text = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(
      separator: " ")
    let url = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue).matches(
      in: text, range: NSRange(text.startIndex..., in: text)
    ).compactMap(\.url).first(where: { url in
      url.scheme == "https"
        && ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com"]
          .contains { host in url.host == host || url.host?.hasSuffix("." + host) == true }
    })
    meeting = Meeting(
      title: event.title ?? "Meeting", start: event.startDate, end: event.endDate, url: url)
  }
}
