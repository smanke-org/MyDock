import AppKit
import EventKit
import SwiftUI
import MyDockKit

/// One EventKit store for the calendar and reminders widgets.
@Observable
@MainActor
final class Events {
    static let shared = Events()
    let store = EKEventStore()
    var events: [EKEvent] = []
    var reminders: [EKReminder] = []
    var calendarDenied = false
    var remindersDenied = false

    func loadEvents() async {
        // Tests and snapshots never trigger permission prompts.
        guard !Store.isOverridden else { return }
        if EKEventStore.authorizationStatus(for: .event) != .fullAccess {
            let ok = (try? await store.requestFullAccessToEvents()) ?? false
            calendarDenied = !ok
            guard ok else { return }
        }
        let start = Date()
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start)!
        let pred = store.predicateForEvents(withStart: Calendar.current.startOfDay(for: start), end: end, calendars: nil)
        events = store.events(matching: pred).filter { $0.endDate > start }.sorted { $0.startDate < $1.startDate }
    }

    func loadReminders() async {
        guard !Store.isOverridden else { return }
        if EKEventStore.authorizationStatus(for: .reminder) != .fullAccess {
            let ok = (try? await store.requestFullAccessToReminders()) ?? false
            remindersDenied = !ok
            guard ok else { return }
        }
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let found: [EKReminder] = await withCheckedContinuation { cont in
            store.fetchReminders(matching: pred) { list in
                nonisolated(unsafe) let list = list ?? []
                cont.resume(returning: list)
            }
        }
        reminders = found.sorted {
            ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
        }
    }

    func complete(_ r: EKReminder) {
        r.isCompleted = true
        try? store.save(r, commit: true)
        reminders.removeAll { $0.calendarItemIdentifier == r.calendarItemIdentifier }
    }

    /// A video-call link in the event's URL, location or notes.
    static func meetingLink(_ e: EKEvent) -> URL? {
        let text = [e.url?.absoluteString, e.location, e.notes].compactMap { $0 }.joined(separator: " ")
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let links = detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url) ?? []
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "webex.com", "facetime.apple.com", "whereby.com"]
        return links.first { url in hosts.contains { url.host?.hasSuffix($0) == true } }
    }
}

struct PermissionNote: View {
    let what: String
    let pane: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("MyDock needs access to \(what).").font(.callout)
            Button("Open Privacy Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
            }
        }
        .frame(width: 280, alignment: .leading)
    }
}

// MARK: Calendar

struct CalendarPanel: View {
    private var ev: Events { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Calendar & Meetings").font(.headline)
            if ev.calendarDenied {
                PermissionNote(what: "your calendars", pane: "Privacy_Calendars")
            } else if ev.events.isEmpty {
                Text("Nothing in the next 7 days.").foregroundStyle(.secondary).frame(width: 300, alignment: .leading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                            Text(group.0).font(.caption.bold()).foregroundStyle(.secondary)
                            ForEach(group.1, id: \.eventIdentifier) { e in EventRow(event: e) }
                        }
                    }
                }
                .frame(width: 320, height: min(360, CGFloat(ev.events.count) * 48 + 40))
            }
            Button("Open Calendar") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app")) }
        }
        .padding(Space.lg)
        .task { await ev.loadEvents() }
    }

    private var groups: [(String, [EKEvent])] {
        let cal = Calendar.current
        var out: [(String, [EKEvent])] = []
        for e in ev.events {
            let title = cal.isDateInToday(e.startDate) ? "Today" : cal.isDateInTomorrow(e.startDate) ? "Tomorrow"
                : e.startDate.formatted(.dateTime.weekday(.wide).month().day())
            if out.last?.0 == title { out[out.count - 1].1.append(e) } else { out.append((title, [e])) }
        }
        return out
    }
}

struct EventRow: View {
    let event: EKEvent

    var body: some View {
        HStack(spacing: Space.sm) {
            RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: event.calendar.cgColor)).frame(width: 4, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title ?? "Event").lineLimit(1)
                Text(event.isAllDay ? "All day"
                     : "\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let link = Events.meetingLink(event) {
                Button("Join") { NSWorkspace.shared.open(link) }.buttonStyle(.borderedProminent).controlSize(.small)
            }
        }
    }
}

// MARK: Reminders & todos

struct RemindersPanel: View {
    let model: AppModel
    @State private var newTodo = ""
    private var ev: Events { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Reminders & Todos").font(.headline)
            if ev.remindersDenied {
                PermissionNote(what: "your reminders", pane: "Privacy_Reminders")
            } else if !ev.reminders.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        ForEach(ev.reminders.prefix(20), id: \.calendarItemIdentifier) { r in
                            Toggle(isOn: Binding(get: { false }, set: { if $0 { ev.complete(r) } })) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(r.title ?? "")
                                    if let due = r.dueDateComponents?.date {
                                        Text(due, format: .dateTime.month().day().hour().minute())
                                            .font(.caption).foregroundStyle(due < Date() ? .red : .secondary)
                                    }
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
                .frame(height: min(220, CGFloat(ev.reminders.count) * 36))
            }
            Divider()
            Text("Quick todos").font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(model.layout.widgets.todos) { t in
                Toggle(t.title, isOn: Binding(
                    get: { t.done },
                    set: { v in if let i = model.layout.widgets.todos.firstIndex(where: { $0.id == t.id }) { model.layout.widgets.todos[i].done = v } }))
                    .toggleStyle(.checkbox)
                    .strikethrough(t.done)
                    .foregroundStyle(t.done ? .secondary : .primary)
            }
            HStack {
                TextField("New todo", text: $newTodo).textFieldStyle(.roundedBorder).onSubmit(add)
                if model.layout.widgets.todos.contains(where: \.done) {
                    Button("Clear Done") { model.layout.widgets.todos.removeAll(where: \.done) }
                }
            }
        }
        .padding(Space.lg)
        .frame(width: 320)
        .task { await ev.loadReminders() }
        .onAppear { NSApp.activate() }
    }

    private func add() {
        let t = newTodo.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        model.layout.widgets.todos.append(Todo(title: t))
        newTodo = ""
    }
}

// MARK: Notes

struct NotesPanel: View {
    let model: AppModel

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("Notes").font(.headline)
            TextEditor(text: $model.layout.widgets.notes)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(Space.xs)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .frame(width: 320, height: 240)
            Text("Saved as you type.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(Space.lg)
        .onAppear { NSApp.activate() }
    }
}

// MARK: Mail

/// Unread count from Mail through AppleScript (asks for Automation permission once).
@Observable
@MainActor
final class MailStatus {
    static let shared = MailStatus()
    var unread: Int?
    var error: String?

    func refresh() {
        guard !Store.isOverridden else { return }
        let isRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.mail" }
        guard isRunning else { unread = nil; error = "Mail isn't open."; return }
        let script = NSAppleScript(source: "tell application \"Mail\" to get unread count of inbox")
        var err: NSDictionary?
        let result = script?.executeAndReturnError(&err)
        if let result { unread = Int(result.int32Value); error = nil } else { error = "MyDock isn't allowed to read Mail." }
    }
}

struct MailPanel: View {
    private var mail: MailStatus { .shared }

    var body: some View {
        VStack(spacing: Space.md) {
            Text("Mail").font(.headline)
            if let n = mail.unread {
                Text("\(n)").font(.system(size: 40, weight: .semibold, design: .rounded))
                Text(n == 1 ? "unread message" : "unread messages").foregroundStyle(.secondary)
            } else if let e = mail.error {
                Text(e).foregroundStyle(.secondary)
            }
            Button("Open Mail") { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mail.app")) }
                .buttonStyle(.borderedProminent)
        }
        .padding(Space.lg)
        .frame(width: 220)
        .onAppear { mail.refresh() }
    }
}
