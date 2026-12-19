import AppKit
import SwiftUI
import EventKit

struct NotchAgendaItem: Identifiable, Sendable {
    let id: String
    let title: String
    let date: Date
    let calendar: String
    let isReminder: Bool
    let isAllDay: Bool
    let joinURL: URL?
}

enum NotchMeetingLink {
    static func find(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url).first { url in
            guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), let host = url.host?.lowercased() else { return false }
            return ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com"].contains { host == $0 || host.hasSuffix("." + $0) }
        }
    }
}

@MainActor
final class NotchEventsStore: ObservableObject {
    static let shared = NotchEventsStore()
    @Published private(set) var items: [NotchAgendaItem] = []
    @Published private(set) var error: String?
    @Published private(set) var calendarAllowed = false
    @Published private(set) var remindersAllowed = false
    @Published private(set) var requesting = false
    private let store = EKEventStore()
    private var timer: Timer?
    private var changeObserver: NSObjectProtocol?
    private var generation = 0
    func start() {
        guard timer == nil else { return }
        refresh()
        let timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        timer.tolerance = 5.0
        self.timer = timer
        changeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in Task { @MainActor in self?.refresh() } }
    }
    func request(events: Bool) {
        requesting = true; error = nil
        Task {
            do {
                let granted: Bool
                if #available(macOS 14, *) {
                    if events { granted = try await store.requestFullAccessToEvents() }
                    else { granted = try await store.requestFullAccessToReminders() }
                } else { granted = try await store.requestAccess(to: events ? .event : .reminder) }
                if !granted { error = "Access was not granted. Enable Auvylet in System Settings → Privacy & Security → \(events ? "Calendars" : "Reminders")." }
            } catch { self.error = error.localizedDescription }
            requesting = false; refresh()
        }
    }
    private func allowed(_ entity: EKEntityType) -> Bool {
        let status = EKEventStore.authorizationStatus(for: entity)
        if #available(macOS 14, *) { return status == .fullAccess }
        return status == .authorized
    }
    func refresh() {
        calendarAllowed = allowed(.event); remindersAllowed = allowed(.reminder)
        generation += 1; let revision = generation
        let now = Date(); let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 2, to: start)!
        var events: [NotchAgendaItem] = []
        if calendarAllowed {
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            events = store.events(matching: predicate).filter { $0.endDate > now }.map { event in
                let text = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(separator: "\n")
                return NotchAgendaItem(id: "event:\(event.eventIdentifier ?? event.calendarItemIdentifier):\(event.startDate.timeIntervalSince1970)", title: event.title ?? "Event", date: event.startDate,
                                      calendar: event.calendar.title, isReminder: false, isAllDay: event.isAllDay, joinURL: NotchMeetingLink.find(in: text))
            }
        }
        items = events.sorted { $0.date < $1.date }; notifyDue(now: now)
        if remindersAllowed {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
            store.fetchReminders(matching: predicate) { [weak self] reminders in
                let reminders = (reminders ?? []).compactMap { reminder -> NotchAgendaItem? in
                    guard let components = reminder.dueDateComponents, let date = Calendar.current.date(from: components) else { return nil }
                    return NotchAgendaItem(id: "reminder:" + reminder.calendarItemIdentifier, title: reminder.title ?? "Reminder", date: date,
                                          calendar: reminder.calendar.title, isReminder: true, isAllDay: components.hour == nil, joinURL: nil)
                }
                Task { @MainActor in
                    guard let self, self.generation == revision else { return }
                    self.items = (events + reminders).sorted { $0.date < $1.date }; self.notifyDue(now: now)
                }
            }
        }
    }
    private func notifyDue(now: Date) {
        for item in items where !item.isAllDay {
            let seconds = item.date.timeIntervalSince(now)
            if (!item.isReminder && seconds > 0 && seconds <= 300) || (item.isReminder && seconds <= 0 && seconds > -60) {
                NotchNotificationStore.shared.post(id: item.id, title: item.title, message: item.isReminder ? "Reminder due now" : "Starts in \(max(1, Int(ceil(seconds / 60)))) min · \(item.calendar)", bundleID: item.isReminder ? "com.apple.reminders" : "com.apple.iCal")
            }
        }
    }
}

struct NotchEventsView: View {
    @ObservedObject private var store = NotchEventsStore.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Label("Today & tomorrow", systemImage: "calendar").font(.headline); Spacer(); Button("Refresh", action: store.refresh) }
            HStack {
                if !store.calendarAllowed { Button("Connect Calendars") { store.request(events: true) } }
                if !store.remindersAllowed { Button("Connect Reminders") { store.request(events: false) } }
            }.disabled(store.requesting)
            if let error = store.error { Text(error).foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true) }
            if store.items.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.checkmark").font(.system(size: 30)).foregroundStyle(.secondary)
                    Text("Room in your day").font(.headline)
                    Text(store.calendarAllowed || store.remindersAllowed ? "No upcoming events or due reminders." : "Connect your calendars and reminders to see what’s next.").foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, minHeight: 140)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(store.items) { item in
                            HStack(spacing: 12) {
                                Image(systemName: item.isReminder ? "checklist" : "calendar").foregroundStyle(item.isReminder ? .orange : .mint).frame(width: 24)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).fontWeight(.medium).lineLimit(2)
                                    HStack(spacing: 5) {
                                        Text(item.date, format: .dateTime.weekday(.wide).month(.abbreviated).day())
                                        if item.isAllDay { Text("· All day") } else { Text(item.date, style: .time) }
                                        Text("· \(item.calendar)").lineLimit(1)
                                    }.font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let url = item.joinURL { Button("Join") { NSWorkspace.shared.open(url) }.buttonStyle(.borderedProminent).tint(.mint) }
                            }
                        }
                    }.padding(.vertical, 8)
                }
            }
            Text("Includes all accounts available in macOS Calendar and Reminders. Event alerts appear five minutes before they start.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(18).onAppear { store.start() }
    }
}
