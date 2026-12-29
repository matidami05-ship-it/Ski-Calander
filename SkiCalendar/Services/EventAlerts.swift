import EventKit
import Observation
import UserNotifications

/// Ski Calendar's own notifications for the alerts saved in each event.
enum EventAlerts {
    static let category = "event"
    private static let prefix = "alert-"
    /// iOS keeps 64 waiting notifications per app. This leaves room for morning summaries and snoozes.
    private static let limit = 48

    private struct Alert {
        let id: String
        let fire: Date
        let title: String
        let body: String
        let day: Date
    }

    /// Replaces the waiting alerts with what the calendars say now.
    static func schedule(prefs: Prefs, store: EKEventStore? = nil) async {
        let center = UNUserNotificationCenter.current()
        var alerts: [Alert] = []
        if prefs.eventAlerts && EventReader.hasAccess {
            alerts = upcoming(in: store ?? EKEventStore(), hidden: prefs.hidden, merge: prefs.mergeDuplicates)
        }

        let wanted = Set(alerts.map(\.id))
        let waiting = await center.pendingNotificationRequests().map(\.identifier)
        let old = waiting.filter { $0.hasPrefix(prefix) && !wanted.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: old)

        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.categoryIdentifier = category
            content.userInfo = ["day": alert.day.timeIntervalSince1970]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: alert.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))
        }
    }

    private static func upcoming(in store: EKEventStore, hidden: Set<String>, merge: Bool) -> [Alert] {
        let now = Date()
        let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(
            withStart: Cal.day(now), end: Cal.add(30, .day, to: now), calendars: calendars
        )
        var seen: Set<String> = []
        var found: [Alert] = []
        for live in store.events(matching: predicate) where live.status != .canceled && live.hasAlarms {
            let event = CalEvent(live)
            for alarm in live.alarms ?? [] where alarm.proximity == .none {
                let fire: Date = alarm.absoluteDate ?? event.start.addingTimeInterval(alarm.relativeOffset)
                guard fire > now else { continue }
                let name = merge ? event.duplicateKey : event.id
                let id = "\(prefix)\(name)|\(Int(fire.timeIntervalSince1970))"
                guard seen.insert(id).inserted else { continue }
                found.append(Alert(id: id, fire: fire, title: event.title, body: body(event, at: fire), day: Cal.day(event.start)))
            }
        }
        return Array(found.sorted { $0.fire < $1.fire }.prefix(limit))
    }

    private static func body(_ event: CalEvent, at fire: Date) -> String {
        let calendar = Calendar.current
        var day = event.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        if calendar.isDate(event.start, inSameDayAs: fire) {
            day = "Today"
        } else if calendar.isDate(event.start, inSameDayAs: Cal.add(1, .day, to: fire)) {
            day = "Tomorrow"
        }
        let time = event.isAllDay ? day : "\(day) at \(event.start.formatted(date: .omitted, time: .shortened))"
        let place = event.location.components(separatedBy: "\n")[0]
        return place.isEmpty ? time : "\(time)\n\(place)"
    }

    /// Lets someone check that notifications come through.
    static func sendTest() async {
        let content = UNMutableNotificationContent()
        content.title = "Alerts are working"
        content.body = "Ski Calendar will let you know before your events."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "test", content: content, trigger: trigger)
        )
    }
}

/// Shows alerts while the app is open, and handles taps and snoozing.
@Observable
final class NotificationHandler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationHandler()

    /// The day of the alert someone tapped, until the app has opened it.
    var tappedDay: Date?

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let actions = [10, 60].map { minutes in
            UNNotificationAction(
                identifier: "snooze-\(minutes)",
                title: minutes == 60 ? "Remind me in 1 hour" : "Remind me in \(minutes) minutes"
            )
        }
        center.setNotificationCategories([
            UNNotificationCategory(identifier: EventAlerts.category, actions: actions, intentIdentifiers: [])
        ])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        let action = response.actionIdentifier
        if action.hasPrefix("snooze-"), let minutes = Double(action.dropFirst(7)) {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: minutes * 60, repeats: false)
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)) { _ in
                completionHandler()
            }
            return
        }
        if let seconds = content.userInfo["day"] as? Double {
            let day = Date(timeIntervalSince1970: seconds)
            DispatchQueue.main.async { self.tappedDay = day }
        }
        completionHandler()
    }
}
