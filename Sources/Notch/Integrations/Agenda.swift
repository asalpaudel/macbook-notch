import EventKit
import Observation

@Observable final class Agenda {
  var meeting: Meeting?
  var calendars: [EKCalendar] = []
  var reminders = [EKReminder]()
  var reminderMessage = "Connect Reminders"
  var usesReminders = UserDefaults.standard.bool(forKey: "reminders")
  private var generation = 0
  func refreshReminders(request: Bool = false) {
    generation += 1
    let token = generation
    guard usesReminders else {
      reminders = []
      return
    }
    guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
      reminders = []
      reminderMessage = "Allow Reminders access in Settings"
      if request {
        calendar.requestFullAccessToReminders { granted, _ in
          DispatchQueue.main.async { if granted { self.refreshReminders() } }
        }
      }
      return
    }
    let predicate = calendar.predicateForIncompleteReminders(
      withDueDateStarting: nil, ending: nil, calendars: nil)
    calendar.fetchReminders(matching: predicate) { items in
      DispatchQueue.main.async {
        guard self.generation == token else { return }
        self.reminders = (items ?? []).sorted {
          ($0.dueDateComponents?.date ?? .distantFuture)
            < ($1.dueDateComponents?.date ?? .distantFuture)
        }
        self.reminderMessage = items == nil ? "Could not load reminders" : "Add a reminder"
      }
    }
  }
  func saveReminder(_ text: String, completing item: EKReminder? = nil) throws {
    guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else {
      throw OperationFailure("Check Reminders access in System Settings.")
    }
    let reminder = item ?? EKReminder(eventStore: calendar)
    if item == nil {
      guard let list = calendar.defaultCalendarForNewReminders() else {
        throw OperationFailure("Select a default list in Reminders.")
      }
      reminder.calendar = list
      reminder.title = text
    } else {
      reminder.isCompleted = true
    }
    do { try calendar.save(reminder, commit: true) } catch {
      reminder.reset()
      throw error
    }
    refreshReminders()
  }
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
    let available = calendar.calendars(for: .event)
    if calendars.map(\.calendarIdentifier) != available.map(\.calendarIdentifier) {
      calendars = available
    }
    let selected = UserDefaults.standard.string(forKey: "calendarID") ?? ""
    let matching = available.filter { $0.calendarIdentifier == selected }
    if !selected.isEmpty && matching.isEmpty {
      calendarMessage = "Choose another calendar in Settings"
      meeting = nil
      return
    }
    let filter = calendar.predicateForEvents(
      withStart: now, end: end, calendars: selected.isEmpty ? nil : matching)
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
