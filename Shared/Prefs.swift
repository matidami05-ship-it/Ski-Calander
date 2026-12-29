import Observation
import SwiftUI

/// Settings shared by the app and its widgets through the App Group.
@Observable
final class Prefs {
    static let defaults = UserDefaults(suiteName: "group.com.skistudio.calendar") ?? .standard

    var themeID: String { didSet { Self.defaults.set(themeID, forKey: "theme") } }
    /// 0 follows the iPhone; otherwise 1 is Sunday and 2 is Monday.
    var weekStart: Int { didSet { Self.defaults.set(weekStart, forKey: "weekStart") } }
    var hidden: Set<String> { didSet { Self.defaults.set(Array(hidden), forKey: "hiddenCalendars") } }
    var mergeDuplicates: Bool { didSet { Self.defaults.set(mergeDuplicates, forKey: "mergeDuplicates") } }
    var showWeather: Bool { didSet { Self.defaults.set(showWeather, forKey: "showWeather") } }
    /// Empty uses the iPhone's default calendar.
    var defaultCalendar: String { didSet { Self.defaults.set(defaultCalendar, forKey: "defaultCalendar") } }
    var defaultMinutes: Int { didSet { Self.defaults.set(defaultMinutes, forKey: "defaultMinutes") } }
    /// Seconds before the start, or -1 for no alert.
    var defaultAlert: Int { didSet { Self.defaults.set(defaultAlert, forKey: "defaultAlert") } }
    var eventAlerts: Bool { didSet { Self.defaults.set(eventAlerts, forKey: "eventAlerts") } }
    var morningSummary: Bool { didSet { Self.defaults.set(morningSummary, forKey: "morningSummary") } }
    /// Minutes after midnight.
    var morningTime: Int { didSet { Self.defaults.set(morningTime, forKey: "morningTime") } }

    init() {
        let saved = Self.defaults
        saved.register(defaults: [
            "theme": "lake", "mergeDuplicates": true, "showWeather": true, "eventAlerts": true,
            "defaultMinutes": 60, "defaultAlert": 900, "morningTime": 420
        ])
        themeID = saved.string(forKey: "theme") ?? "lake"
        weekStart = saved.integer(forKey: "weekStart")
        hidden = Set(saved.stringArray(forKey: "hiddenCalendars") ?? [])
        mergeDuplicates = saved.bool(forKey: "mergeDuplicates")
        showWeather = saved.bool(forKey: "showWeather")
        defaultCalendar = saved.string(forKey: "defaultCalendar") ?? ""
        defaultMinutes = saved.integer(forKey: "defaultMinutes")
        defaultAlert = saved.integer(forKey: "defaultAlert")
        eventAlerts = saved.bool(forKey: "eventAlerts")
        morningSummary = saved.bool(forKey: "morningSummary")
        morningTime = saved.integer(forKey: "morningTime")
    }

    var theme: Theme { Theme.all.first { $0.id == themeID } ?? Theme.all[0] }

    /// Changes whenever the set of events to show would change.
    var filterKey: String { hidden.sorted().joined(separator: ",") + "|\(mergeDuplicates)|\(weekStart)" }
}
