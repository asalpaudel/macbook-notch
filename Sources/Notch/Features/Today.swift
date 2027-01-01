import EventKit
import SwiftUI

struct TodayView: View {
  let session: Session
  @AppStorage("minutes") var minutes = 25
  @State var adding = false
  @State var task = ""
  @FocusState var focused: Bool
  func add() {
    if !task.trimmingCharacters(in: .whitespaces).isEmpty {
      if session.store.agenda.usesReminders {
        do { try session.store.agenda.saveReminder(task) } catch {
          session.store.show(
            .init(title: "Reminders", text: error.localizedDescription, tab: .today))
          return
        }
      } else {
        session.store.data.tasks.insert(Todo(text: task), at: 0)
      }
    }
    task = ""
    adding = false
    session.editing = false
  }
  var body: some View {
    let store = session.store
    ZStack {
      line(Date.now.formatted(.dateTime.weekday(.abbreviated).month().day()), 14, .semibold).left(
        19, 19, 83)
      tool("Quick actions", "magnifyingglass", 14, .sky) { session.tools(.palette) }.at(116, 19)
      tool("Developer activity", "terminal", 13, .ash) {
        (NSApp.delegate as? AppDelegate)?.showDeveloper()
      }.at(348, 19)
      tool(
        store.agenda.usesReminders ? "Show local tasks" : "Show Apple Reminders",
        "list.bullet.circle", 16, store.agenda.usesReminders ? .sky : .ash
      ) {
        store.agenda.usesReminders.toggle()
        UserDefaults.standard.set(store.agenda.usesReminders, forKey: "reminders")
        store.agenda.refreshReminders(request: true)
      }.disabled(adding).at(387, 19)
      tool("New task", adding ? "checkmark" : "plus", 14, .sky) {
        if adding {
          add()
        } else {
          session.takeFocus?()
          session.editing = true
          adding = true
          focused = true
        }
      }.at(428, 19)
      RoundedRectangle(cornerRadius: 14).fill(Color.tile).frame(width: 418, height: 65).at(230, 73)
      if let m = store.agenda.meeting {
        Capsule().fill(Color(0xa991ff)).frame(width: 3.5, height: 39).at(35, 73)
        line(m.title, 15, .semibold).left(47, 63, 209)
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
          let remaining = Int(ceil(m.start.timeIntervalSince(ctx.date)))
          line(
            remaining <= 0
              ? "Now"
              : remaining < 3600
                ? "in " + clock(remaining) : "in \(remaining/3600)h \(remaining%3600/60)m", 12,
            .medium, .sky
          ).monospacedDigit()
        }.at(300, 63)
        line(
          m.start.formatted(date: .omitted, time: .shortened) + " – "
            + m.end.formatted(date: .omitted, time: .shortened), 12.5, .regular, .ash
        ).left(47, 84, 290)
        if let url = m.url {
          chip("Join", 64, Color(0xc8b3ff)) { NSWorkspace.shared.open(url) }.help(
            url.host ?? "Open link"
          ).at(391, 73)
        }
      } else {
        Button {
          store.agenda.refreshCalendar(request: true)
        } label: {
          Label(store.agenda.calendarMessage, systemImage: "calendar").font(
            .system(size: 14, weight: .medium)
          ).foregroundStyle(Color.sky)
        }.at(230, 73)
      }
      if adding {
        TextField(store.agenda.usesReminders ? "New Apple reminder" : "New task", text: $task)
          .focused($focused).textFieldStyle(.plain).onSubmit(add)
          .left(28, 129, 400)
      } else if store.agenda.usesReminders {
        if store.agenda.reminders.isEmpty {
          line(store.agenda.reminderMessage, 13, .regular, .sky).left(28, 129, 387)
        } else {
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(store.agenda.reminders, id: \.calendarItemIdentifier) { item in
                HStack {
                  tool("Complete reminder", "circle", 15, .sky) {
                    do { try store.agenda.saveReminder("", completing: item) } catch {
                      store.show(
                        .init(title: "Reminders", text: error.localizedDescription, tab: .today))
                    }
                  }.disabled(!item.calendar.allowsContentModifications)
                  line(item.title ?? "Reminder", 14)
                  Spacer()
                  line(item.calendar.title, 11, .medium, .ash)
                }.frame(height: 35)
              }
            }
          }.frame(width: 418, height: 35).at(230, 129)
        }
      } else if store.data.tasks.isEmpty {
        Button {
          adding = true
          session.takeFocus?()
          focused = true
          session.editing = true
        } label: {
          Label("Add a task", systemImage: "circle").font(.system(size: 14))
        }.left(26, 129, 300)
      } else {
        ScrollView {
          VStack(spacing: 0) {
            ForEach(store.data.tasks) { t in
              HStack {
                tool(
                  "Complete", t.done ? "checkmark.circle.fill" : "circle", 15, t.done ? .leaf : .ash
                ) {
                  if let i = store.data.tasks.firstIndex(where: { $0.id == t.id }) {
                    store.data.tasks[i].done.toggle()
                  }
                }
                line(t.text, 14, .regular, t.done ? .ash : .white).strikethrough(t.done)
                Spacer()
                tool("Remove", "xmark", 11) { store.data.tasks.removeAll { $0.id == t.id } }
              }.frame(height: 35)
            }
          }
        }.frame(width: 418, height: 35).at(230, 129)
      }
      tool("More timers", "timer", 15, .peach) { session.tools(.timers) }.at(401, 177)
      Color.tile.frame(width: 414, height: 1).at(230, 151)
      Button {
        if !store.activeTimer { store.toggleTimer(minutes: minutes) }
        session.focus = true
      } label: {
        HStack {
          glyph("timer", 15, .peach)
          line("Focus timer", 14, .medium)
          Spacer()
          line(
            store.data.remaining(store.focusNow).map(clock) ?? "\(minutes) min", 13, .medium, .ash)
          glyph(store.activeTimer ? "arrow.up.right.circle.fill" : "play.circle.fill", 21, .peach)
        }
        .frame(width: 315, height: 32)
      }.at(184, 177)
      Color.tile.frame(width: 1, height: 20).at(365, 177)
    }.onAppear {
      store.agenda.refreshCalendar()
      store.agenda.refreshReminders()
    }
  }
}
struct FocusView: View {
  let session: Session
  var body: some View {
    let store = session.store
    let seconds = store.data.remaining(store.focusNow) ?? 0
    ZStack {
      glyph("timer", 14, .peach).at(30, 18)
      line("Focus", 12, .medium, .peach).at(62, 18)
      tool("Back to Today", "xmark", 12) { session.focus = false }.at(332, 18)
      line(clock(seconds), 46, .medium).monospacedDigit().left(26, 78, 183)
      line("of \(store.data.duration/60) min", 12, .medium, .ash).left(29, 113, 140)
      Button {
        store.toggleTimer(minutes: 25)
      } label: {
        glyph(store.data.paused == nil ? "pause.fill" : "play.fill", 15, .peach).frame(
          width: 42, height: 42
        ).background(Color(0x3a241e), in: Circle())
      }.at(247, 84)
      Button {
        store.stop()
        session.focus = false
      } label: {
        glyph("stop.fill", 14).frame(width: 42, height: 42).background(Color.tile, in: Circle())
      }.at(302, 84)
      Meter(value: 1 - Double(seconds) / Double(store.data.duration), color: .peach).frame(
        width: 306, height: 12
      ).at(180, 139)
    }
  }
}
