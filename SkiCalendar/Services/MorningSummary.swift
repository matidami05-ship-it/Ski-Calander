import BackgroundTasks
import EventKit
import UserNotifications

/// A notification each morning listing the day's events.
enum MorningSummary {
    static let taskID = "com.skistudio.calendar.refresh"

    static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Rewrites the next seven mornings from the current events.
    static func schedule(days: [Date: [CalEvent]], prefs: Prefs) async {
        let center = UNUserNotificationCenter.current()
        let today = Cal.day(Date())
        let identifiers = (0..<8).map { "morning-\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard prefs.morningSummary else { return }

        for offset in 0..<8 {
            let day = Cal.add(offset, .day, to: today)
            let fire = Cal.current.date(
                bySettingHour: prefs.morningTime / 60, minute: prefs.morningTime % 60, second: 0, of: day
            ) ?? day
            let events = days[day] ?? []
            guard fire > Date(), !events.isEmpty else { continue }

            let content = UNMutableNotificationContent()
            content.title = events.count == 1 ? "1 thing today" : "\(events.count) things today"
            content.body = events.prefix(5)
                .map { $0.isAllDay ? $0.title : "\($0.start.formatted(date: .omitted, time: .shortened))  \($0.title)" }
                .joined(separator: "\n")
            content.sound = .default
            let when = Cal.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "morning-\(offset)", content: content, trigger: trigger))
        }
    }

    static func planRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: taskID)
        request.earliestBeginDate = Date().addingTimeInterval(3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Runs in the background so alerts and mornings stay right when events change on another device.
    static func backgroundRefresh() async {
        planRefresh()
        guard EventReader.hasAccess else { return }
        let prefs = Prefs()
        let from = Cal.day(Date())
        let to = Cal.add(8, .day, to: from)
        let events = EventReader.events(
            in: EKEventStore(), from: from, to: to, hidden: prefs.hidden, merge: prefs.mergeDuplicates
        )
        await schedule(days: EventReader.byDay(events, from: from, to: to), prefs: prefs)
        await EventAlerts.schedule(prefs: prefs)
    }
}
