import EventKit
import Observation
import SwiftUI
import WidgetKit

struct CalendarInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let account: String
    let color: Color
    let isEditable: Bool
}

struct EventDetails {
    var repeats: String?
    var alerts: [String] = []
    var people: [Person] = []

    struct Person: Identifiable {
        let id = UUID()
        let name: String
        let status: String
        let icon: String
    }
}

enum StoreError: LocalizedError {
    case missing, noCalendar, demo

    var errorDescription: String? {
        switch self {
        case .missing: return "This event was changed or deleted somewhere else. Close it and try again."
        case .noCalendar: return "None of your calendars accept new events. Add one in the Calendar app first."
        case .demo: return "Sample events can't be changed."
        }
    }
}

@MainActor
@Observable
final class CalendarStore {
    enum Access { case unknown, granted, denied }

    private(set) var access: Access
    private(set) var days: [Date: [CalEvent]] = [:]
    private(set) var calendars: [CalendarInfo] = []
    private(set) var today = Cal.day(Date())
    private(set) var isLoaded = false

    @ObservationIgnored let ek = EKEventStore()
    @ObservationIgnored private var wantedYears: Set<Int> = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private let prefs: Prefs
    @ObservationIgnored let isDemo = UserDefaults.standard.bool(forKey: "demo")

    init(prefs: Prefs) {
        self.prefs = prefs
        access = .unknown
        if isDemo {
            access = .granted
        } else {
            refreshAccess()
        }
        let year = Cal.current.component(.year, from: Date())
        wantedYears = [year - 1, year, year + 1]
    }

    // MARK: Access

    private func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .unknown
        default: access = .denied
        }
    }

    func requestAccess() async {
        _ = try? await ek.requestFullAccessToEvents()
        refreshAccess()
        ek.reset()
        reload()
    }

    /// Called when the app comes to the front.
    func wake() {
        today = Cal.day(Date())
        if !isDemo { refreshAccess() }
        reload()
    }

    // MARK: Reading

    func events(on day: Date) -> [CalEvent] { days[Cal.day(day)] ?? [] }

    /// Makes sure the year around a date is loaded.
    func ensure(_ date: Date) {
        let year = Cal.current.component(.year, from: date)
        guard !wantedYears.contains(year) else { return }
        wantedYears.insert(year)
        reload()
    }

    func reload() {
        guard access == .granted else { return }
        if isDemo {
            let events = EventReader.tidy(DemoData.events(around: today), merge: prefs.mergeDuplicates)
            days = EventReader.byDay(events, from: Cal.add(-1, .year, to: today), to: Cal.add(1, .year, to: today))
            calendars = DemoData.calendars
            isLoaded = true
            return
        }

        calendars = ek.calendars(for: .event)
            .map { calendar in
                let rgb = CalEvent.components(calendar.cgColor)
                return CalendarInfo(
                    id: calendar.calendarIdentifier,
                    name: calendar.title,
                    account: calendar.source?.title ?? "Other",
                    color: Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2),
                    isEditable: calendar.allowsContentModifications
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        generation += 1
        let current = generation
        let years = wantedYears
        let hidden = prefs.hidden
        let merge = prefs.mergeDuplicates
        let store = ek
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> [Date: [CalEvent]] in
                var merged: [Date: [CalEvent]] = [:]
                for year in years {
                    let from = Cal.startOfYear(year)
                    let to = Cal.startOfYear(year + 1)
                    let events = EventReader.events(in: store, from: from, to: to, hidden: hidden, merge: merge)
                    merged.merge(EventReader.byDay(events, from: from, to: to)) { first, _ in first }
                }
                return merged
            }.value
            guard current == generation else { return }
            days = result
            isLoaded = true
            WidgetCenter.shared.reloadAllTimelines()
            await MorningSummary.schedule(days: result, prefs: prefs)
            await EventAlerts.schedule(prefs: prefs, store: store)
        }
    }

    /// Every loaded event once, oldest first.
    func search(_ text: String) -> [CalEvent] {
        let words = text.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        var seen: Set<String> = []
        var found: [CalEvent] = []
        for event in days.values.joined() where !seen.contains(event.id) {
            seen.insert(event.id)
            let haystack = "\(event.title) \(event.location) \(event.notes) \(event.calendarName)".lowercased()
            if words.allSatisfy({ haystack.contains($0) }) { found.append(event) }
        }
        return found.sorted { $0.start < $1.start }
    }

    // MARK: Writing

    var editableCalendars: [CalendarInfo] { calendars.filter(\.isEditable) }

    /// The calendar chosen in the iPhone's own Calendar settings.
    var systemCalendarID: String? {
        isDemo ? nil : ek.defaultCalendarForNewEvents?.calendarIdentifier
    }

    var defaultCalendarID: String {
        if editableCalendars.contains(where: { $0.id == prefs.defaultCalendar }) { return prefs.defaultCalendar }
        if let standard = systemCalendarID { return standard }
        return editableCalendars.first?.id ?? ""
    }

    /// Finds the live EventKit object behind one occurrence.
    func ekEvent(for event: CalEvent) -> EKEvent? {
        guard !isDemo else { return nil }
        let predicate = ek.predicateForEvents(
            withStart: event.start.addingTimeInterval(-60),
            end: max(event.end, event.start).addingTimeInterval(60),
            calendars: nil
        )
        return ek.events(matching: predicate).first { candidate in
            let identifier: String = candidate.eventIdentifier ?? candidate.calendarItemIdentifier
            return identifier == event.eventID && candidate.startDate == event.start
        }
    }

    func save(_ draft: Draft, original: CalEvent?, future: Bool) throws {
        guard !isDemo else { throw StoreError.demo }
        let event: EKEvent
        if let original {
            guard let found = ekEvent(for: original) else { throw StoreError.missing }
            event = found
        } else {
            event = EKEvent(eventStore: ek)
        }

        guard let calendar = ek.calendar(withIdentifier: draft.calendarID) ?? ek.defaultCalendarForNewEvents else {
            throw StoreError.noCalendar
        }
        if event.calendar?.calendarIdentifier != calendar.calendarIdentifier { event.calendar = calendar }

        event.title = draft.title.isEmpty ? "New event" : draft.title
        event.isAllDay = draft.isAllDay
        if draft.isAllDay {
            event.startDate = Cal.day(draft.start)
            event.endDate = Cal.day(max(draft.end, draft.start))
        } else {
            event.startDate = draft.start
            event.endDate = max(draft.end, draft.start)
            if original == nil { event.timeZone = .current }
        }
        if (event.location ?? "") != draft.location { event.location = draft.location }
        event.notes = draft.notes.isEmpty ? nil : draft.notes
        event.url = draft.link.isEmpty ? nil : URL(string: draft.link)

        if original == nil || draft.alertChanged {
            event.alarms = draft.alert.map { [EKAlarm(relativeOffset: TimeInterval($0))] }
        }
        if draft.repeatChanged || (original == nil && draft.repeats != .never) {
            event.recurrenceRules = draft.repeats.rule(until: draft.repeatEnd).map { [$0] }
        }

        do {
            try ek.save(event, span: future ? .futureEvents : .thisEvent, commit: true)
        } catch {
            ek.reset()
            throw error
        }
        reload()
    }

    func delete(_ event: CalEvent, future: Bool) throws {
        guard !isDemo else { throw StoreError.demo }
        guard let found = ekEvent(for: event) else { throw StoreError.missing }
        try ek.remove(found, span: future ? .futureEvents : .thisEvent, commit: true)
        reload()
    }

    func details(for event: CalEvent) -> EventDetails {
        var details = EventDetails()
        guard let live = ekEvent(for: event) else { return details }

        let rules = live.recurrenceRules ?? []
        if !rules.isEmpty {
            let (choice, end) = Repeats.read(rules)
            details.repeats = choice == .custom ? "Repeats on a custom schedule" : choice.title
            if let end { details.repeats? += " until \(end.formatted(date: .abbreviated, time: .omitted))" }
        }
        details.alerts = (live.alarms ?? []).map { alarm in
            if let date = alarm.absoluteDate { return date.formatted(date: .abbreviated, time: .shortened) }
            return Draft.alertTitle(Int(alarm.relativeOffset), allDay: event.isAllDay)
        }
        details.people = (live.attendees ?? []).map { person in
            let email = person.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
            let name = person.name ?? email
            switch person.participantStatus {
            case .accepted: return .init(name: name, status: "Going", icon: "checkmark.circle.fill")
            case .declined: return .init(name: name, status: "Not going", icon: "xmark.circle.fill")
            case .tentative: return .init(name: name, status: "Maybe", icon: "questionmark.circle.fill")
            default: return .init(name: name, status: "No reply yet", icon: "circle.dashed")
            }
        }
        return details
    }
}
