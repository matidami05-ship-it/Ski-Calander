import SwiftUI

/// Sample events for the automatic screenshots (launch with -demo YES).
enum DemoData {
    private struct Source { let id: String; let name: String; let rgb: (Double, Double, Double); let editable: Bool }

    private static let sources = [
        Source(id: "home", name: "Home", rgb: (0.35, 0.62, 1.0), editable: true),
        Source(id: "work", name: "Work", rgb: (1.0, 0.55, 0.38), editable: true),
        Source(id: "family", name: "Family", rgb: (0.45, 0.85, 0.55), editable: true),
        Source(id: "holidays", name: "Holidays", rgb: (0.85, 0.5, 0.95), editable: false)
    ]

    static var calendars: [CalendarInfo] {
        sources.map {
            CalendarInfo(id: $0.id, name: $0.name, account: $0.id == "holidays" ? "Other" : "iCloud",
                         color: Color(.sRGB, red: $0.rgb.0, green: $0.rgb.1, blue: $0.rgb.2), isEditable: $0.editable)
        }
    }

    static func events(around today: Date) -> [CalEvent] {
        var list: [CalEvent] = []
        func add(_ day: Int, _ title: String, _ source: Int, _ hour: Double? = nil, _ hours: Double = 1, _ place: String = "") {
            let date = Cal.add(day, .day, to: today)
            let start = date.addingTimeInterval((hour ?? 0) * 3600)
            let from = sources[source]
            list.append(CalEvent(
                id: "\(title)\(day)", eventID: "\(title)\(day)", title: title, location: place, notes: "", url: nil,
                start: start, end: hour == nil ? date.addingTimeInterval(86399) : start.addingTimeInterval(hours * 3600),
                isAllDay: hour == nil, calendarID: from.id, calendarName: from.name,
                red: from.rgb.0, green: from.rgb.1, blue: from.rgb.2,
                isRecurring: false, isEditable: from.editable, needsReply: false
            ))
        }
        add(0, "Site walk-through", 1, 9, 1.5, "Main Street")
        add(0, "Lunch with Dana", 0, 12, 1, "Harbor Cafe")
        add(0, "Pick up skis", 2, 17.5, 0.5)
        add(1, "Payday", 0)
        add(1, "Dentist", 0, 13, 1)
        add(2, "Dinner at Mom's", 2, 18, 2.5)
        add(3, "Rent due", 0)
        add(3, "Public holiday", 3)
        add(5, "Morning run", 0, 7, 1)
        add(5, "Planning", 1, 9.5, 2)
        add(5, "Call supplier", 1, 10, 1)
        add(6, "Swim class", 2, 16, 1)
        for week in -6...12 {
            add(week * 7 - 1, "Team check-in", 1, 10, 1)
            add(week * 7 + 4, "Family dinner", 2, 18, 2)
            add(week * 7 + 2, "Workshop", 1, 8, Double(abs(week) % 5) + 1)
        }
        return list
    }
}
