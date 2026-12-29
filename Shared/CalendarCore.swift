import EventKit
import SwiftUI

/// The calendar used everywhere, with the person's choice of first weekday.
enum Cal {
    static var current: Calendar {
        var calendar = Calendar.current
        let first = Prefs.defaults.integer(forKey: "weekStart")
        if first > 0 { calendar.firstWeekday = first }
        return calendar
    }

    static func day(_ date: Date) -> Date { current.startOfDay(for: date) }

    static func add(_ count: Int, _ unit: Calendar.Component, to date: Date) -> Date {
        current.date(byAdding: unit, value: count, to: date) ?? date
    }

    /// Evenly spaced dates, such as 500 days in a row.
    static func series(from start: Date, count: Int, _ unit: Calendar.Component) -> [Date] {
        let calendar = current
        return (0..<count).compactMap { calendar.date(byAdding: unit, value: $0, to: start) }
    }

    static func startOfWeek(_ date: Date) -> Date {
        current.dateInterval(of: .weekOfYear, for: date)?.start ?? day(date)
    }

    static func startOfMonth(_ date: Date) -> Date {
        current.dateInterval(of: .month, for: date)?.start ?? day(date)
    }

    static func startOfYear(_ year: Int) -> Date {
        current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
    }

    static func week(of date: Date) -> [Date] {
        let start = startOfWeek(date)
        return series(from: start, count: 7, .day)
    }

    /// The days of a month in rows of seven. Nil cells belong to the neighboring months.
    static func weeks(inMonth date: Date) -> [[Date?]] {
        let calendar = current
        let first = startOfMonth(date)
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: offset)
        for day in series(from: first, count: count, .day) { cells.append(day) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<($0 + 7)]) }
    }

    static func isWeekend(_ date: Date) -> Bool { current.isDateInWeekend(date) }

    static func minutes(_ date: Date, from day: Date) -> Double {
        date.timeIntervalSince(day) / 60
    }
}

/// One occurrence of an event, copied out of EventKit so views never touch live objects.
struct CalEvent: Identifiable, Hashable {
    var id: String
    var eventID: String
    var title: String
    var location: String
    var notes: String
    var url: URL?
    var start: Date
    var end: Date
    var isAllDay: Bool
    var calendarID: String
    var calendarName: String
    var red: Double
    var green: Double
    var blue: Double
    var isRecurring: Bool
    var isEditable: Bool
    var needsReply: Bool

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// The last moment that still counts as part of the event.
    var lastMoment: Date { max(start, end.addingTimeInterval(-1)) }

    var isMultiDay: Bool { !Calendar.current.isDate(start, inSameDayAs: lastMoment) }

    var timeText: String {
        if isAllDay { return "All day" }
        let from = start.formatted(date: .omitted, time: .shortened)
        if end <= start { return from }
        return "\(from) – \(end.formatted(date: .omitted, time: .shortened))"
    }

    /// Time as it applies to one day of an event that spans several.
    func timeText(on day: Date) -> String {
        guard !isAllDay, isMultiDay else { return timeText }
        let next = Cal.add(1, .day, to: day)
        if start >= day { return "From \(start.formatted(date: .omitted, time: .shortened))" }
        if end <= next { return "Until \(end.formatted(date: .omitted, time: .shortened))" }
        return "All day"
    }

    /// Two copies of the same event (such as the same holiday in two calendars) share this key.
    var duplicateKey: String {
        let plain = title
            .replacingOccurrences(of: "’", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return "\(plain)|\(isAllDay)|\(Int(start.timeIntervalSince1970))|\(Int(end.timeIntervalSince1970))"
    }
}

extension CalEvent {
    init(_ event: EKEvent) {
        let calendar: EKCalendar? = event.calendar
        let identifier: String = event.eventIdentifier ?? event.calendarItemIdentifier
        let begin: Date = event.startDate ?? Date()
        let rgb = Self.components(calendar?.cgColor)
        let me = (event.attendees ?? []).first { $0.isCurrentUser }
        let name = event.title ?? ""

        self.init(
            id: "\(identifier)|\(Int(begin.timeIntervalSince1970))",
            eventID: identifier,
            title: name.isEmpty ? "Untitled" : name,
            location: event.location ?? "",
            notes: event.notes ?? "",
            url: event.url,
            start: begin,
            end: event.endDate ?? begin,
            isAllDay: event.isAllDay,
            calendarID: calendar?.calendarIdentifier ?? "",
            calendarName: calendar?.title ?? "",
            red: rgb.0,
            green: rgb.1,
            blue: rgb.2,
            isRecurring: event.hasRecurrenceRules || event.isDetached,
            isEditable: calendar?.allowsContentModifications ?? false,
            needsReply: me?.participantStatus == .pending
        )
    }

    static func components(_ color: CGColor?) -> (Double, Double, Double) {
        guard let color,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: space, intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count >= 3
        else { return (0.36, 0.78, 1.0) }
        return (Double(parts[0]), Double(parts[1]), Double(parts[2]))
    }
}

/// Reads events from the iPhone's calendars. Used by the app and the widgets.
enum EventReader {
    static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    static func events(in store: EKEventStore, from: Date, to: Date, hidden: Set<String>, merge: Bool) -> [CalEvent] {
        let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        let all = store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .map { CalEvent($0) }
        return tidy(all, merge: merge)
    }

    /// Sorts events and, when asked, keeps one copy of exact duplicates (an editable one if there is one).
    static func tidy(_ events: [CalEvent], merge: Bool) -> [CalEvent] {
        var result: [CalEvent] = []
        if merge {
            var position: [String: Int] = [:]
            for event in events {
                let key = event.duplicateKey
                if let index = position[key] {
                    if event.isEditable && !result[index].isEditable { result[index] = event }
                } else {
                    position[key] = result.count
                    result.append(event)
                }
            }
        } else {
            result = events
        }
        return result.sorted(by: order)
    }

    static func order(_ a: CalEvent, _ b: CalEvent) -> Bool {
        if a.isAllDay != b.isAllDay { return a.isAllDay }
        if a.start != b.start { return a.start < b.start }
        return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
    }

    /// Files each event under every day it touches between two dates.
    static func byDay(_ events: [CalEvent], from: Date, to: Date) -> [Date: [CalEvent]] {
        let calendar = Cal.current
        var days: [Date: [CalEvent]] = [:]
        for event in events {
            var day = calendar.startOfDay(for: max(event.start, from))
            let last = event.lastMoment
            while day <= last && day < to {
                days[day, default: []].append(event)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        return days.mapValues { $0.sorted(by: order) }
    }
}

/// How full a day is, from 0 (free) to 1 (about eight booked hours).
func dayLoad(_ events: [CalEvent], on day: Date) -> Double {
    let timed = events.filter { !$0.isAllDay }
    guard !timed.isEmpty else { return 0 }
    var minutes = 0.0
    for event in timed {
        let from = max(0, Cal.minutes(event.start, from: day))
        let to = min(1440, Cal.minutes(event.end, from: day))
        minutes += max(30, to - from)
    }
    return min(1, 0.2 + minutes / 600)
}
