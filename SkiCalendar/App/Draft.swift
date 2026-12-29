import EventKit
import Foundation

enum Repeats: String, CaseIterable, Identifiable {
    case never, daily, weekly, biweekly, monthly, yearly, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: return "Never"
        case .daily: return "Every day"
        case .weekly: return "Every week"
        case .biweekly: return "Every 2 weeks"
        case .monthly: return "Every month"
        case .yearly: return "Every year"
        case .custom: return "Custom"
        }
    }

    func rule(until: Date?) -> EKRecurrenceRule? {
        let end = until.map { EKRecurrenceEnd(end: $0) }
        switch self {
        case .never, .custom: return nil
        case .daily: return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: end)
        case .weekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: end)
        case .biweekly: return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: end)
        case .monthly: return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: end)
        case .yearly: return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: end)
        }
    }

    /// Anything this app can't describe exactly is "custom", and is left alone when saving.
    static func read(_ rules: [EKRecurrenceRule]) -> (Repeats, Date?) {
        guard let rule = rules.first else { return (.never, nil) }
        let end = rule.recurrenceEnd?.endDate
        let weekdays = rule.daysOfTheWeek?.count ?? 0
        let monthDays = rule.daysOfTheMonth?.count ?? 0
        let months = rule.monthsOfTheYear?.count ?? 0
        let isPlain = rules.count == 1
            && (rule.recurrenceEnd?.occurrenceCount ?? 0) == 0
            && (rule.setPositions?.isEmpty ?? true)
            && (rule.weeksOfTheYear?.isEmpty ?? true)
            && (rule.daysOfTheYear?.isEmpty ?? true)
        guard isPlain else { return (.custom, end) }

        switch rule.frequency {
        case .daily where rule.interval == 1 && weekdays == 0:
            return (.daily, end)
        case .weekly where rule.interval == 1 && weekdays <= 1:
            return (.weekly, end)
        case .weekly where rule.interval == 2 && weekdays <= 1:
            return (.biweekly, end)
        case .monthly where rule.interval == 1 && weekdays == 0 && monthDays <= 1:
            return (.monthly, end)
        case .yearly where rule.interval == 1 && weekdays == 0 && monthDays <= 1 && months <= 1:
            return (.yearly, end)
        default:
            return (.custom, end)
        }
    }
}

/// What the editor is working on.
struct Draft {
    var title = ""
    var isAllDay = false
    var start: Date
    var end: Date
    var calendarID: String
    var repeats: Repeats = .never
    var repeatEnd: Date?
    /// Seconds relative to the start (negative is before). Nil means no alert.
    var alert: Int?
    var location = ""
    var notes = ""
    var link = ""
    var alertChanged = false
    var repeatChanged = false

    /// A new event. Without a time it starts at the next full hour.
    init(at date: Date?, hasTime: Bool, calendarID: String, minutes: Int, alertBefore: Int) {
        let calendar = Cal.current
        let now = Date()
        var begin = date ?? now
        if !hasTime {
            let hour = min(23, calendar.component(.hour, from: now) + 1)
            begin = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: begin) ?? begin
        }
        start = begin
        end = begin.addingTimeInterval(Double(max(5, minutes)) * 60)
        self.calendarID = calendarID
        alert = alertBefore < 0 ? nil : -alertBefore
    }

    init(_ event: CalEvent, live: EKEvent?) {
        title = event.title
        isAllDay = event.isAllDay
        start = event.start
        end = event.end
        calendarID = event.calendarID
        location = event.location
        notes = event.notes
        link = event.url?.absoluteString ?? ""
        let found = Repeats.read(live?.recurrenceRules ?? [])
        repeats = found.0
        repeatEnd = found.1
        if let alarm = live?.alarms?.first, alarm.absoluteDate == nil { alert = Int(alarm.relativeOffset) }
    }

    static let timedAlerts = [0, -300, -600, -900, -1800, -3600, -7200, -86400, -172800, -604800]
    /// Measured from midnight, so these ring at 9 in the morning.
    static let allDayAlerts = [32400, -54000, -140400, -572400]

    static func alertTitle(_ seconds: Int, allDay: Bool) -> String {
        if allDay {
            switch seconds {
            case 32400: return "That day at 9 AM"
            case -54000: return "1 day before at 9 AM"
            case -140400: return "2 days before at 9 AM"
            case -572400: return "1 week before at 9 AM"
            default: break
            }
        }
        if seconds == 0 { return "At the start" }
        let minutes = abs(seconds) / 60
        let side = seconds < 0 ? "before" : "after the start"
        func text(_ count: Int, _ unit: String) -> String { "\(count) \(unit)\(count == 1 ? "" : "s") \(side)" }
        if minutes % 10080 == 0 { return text(minutes / 10080, "week") }
        if minutes % 1440 == 0 { return text(minutes / 1440, "day") }
        if minutes % 60 == 0 { return text(minutes / 60, "hour") }
        return text(minutes, "minute")
    }
}
