import Combine
import EventKit
import Observation
import SwiftUI

enum Screen: String { case days, month, week, year }

enum Sheet: Identifiable {
    case new(Date?, hasTime: Bool)
    case day(Date)
    case event(CalEvent)
    case search
    case settings

    var id: String {
        switch self {
        case .new: return "new"
        case .day(let date): return "day\(date.timeIntervalSince1970)"
        case .event(let event): return event.id
        case .search: return "search"
        case .settings: return "settings"
        }
    }
}

/// Where the person is in the app.
@MainActor
@Observable
final class Router {
    var screen: Screen = .days
    var sheet: Sheet?
    var selectedDay = Cal.day(Date())
    /// The month to show when a month is picked in the year view.
    var month = Cal.startOfMonth(Date())
    /// Goes up each time someone asks to go back to today.
    var todayTaps = 0

    func goToToday() {
        selectedDay = Cal.day(Date())
        month = Cal.startOfMonth(Date())
        todayTaps += 1
    }
}

@main
struct SkiCalendarApp: App {
    @State private var prefs: Prefs
    @State private var store: CalendarStore
    @State private var router = Router()
    @State private var weather = WeatherModel()

    init() {
        NotificationHandler.shared.start()
        let prefs = Prefs()
        _prefs = State(initialValue: prefs)
        _store = State(initialValue: CalendarStore(prefs: prefs))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(prefs)
                .environment(store)
                .environment(router)
                .environment(weather)
        }
        .backgroundTask(.appRefresh(MorningSummary.taskID)) {
            await MorningSummary.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @Environment(Prefs.self) private var prefs
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(WeatherModel.self) private var weather
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if store.access == .granted {
                MainTabs().id(prefs.weekStart)
            } else {
                AccessView()
            }
        }
        .tint(prefs.theme.accent)
        .preferredColorScheme(prefs.theme.scheme)
        .onAppear {
            store.reload()
            openRequestedScreen()
        }
        .task(id: "\(store.access == .granted)\(prefs.showWeather)") {
            guard store.access == .granted, !store.isDemo else { return }
            if prefs.showWeather { await weather.refresh() } else { weather.clear() }
        }
        .task(id: store.access == .granted) {
            guard store.access == .granted, prefs.eventAlerts, !store.isDemo else { return }
            _ = await MorningSummary.askPermission()
            await EventAlerts.schedule(prefs: prefs)
        }
        .onChange(of: NotificationHandler.shared.tappedDay, initial: true) { _, day in
            guard let day else { return }
            NotificationHandler.shared.tappedDay = nil
            router.sheet = .day(Cal.day(day))
        }
        .onChange(of: prefs.filterKey) { store.reload() }
        .onChange(of: phase) { _, new in
            switch new {
            case .active:
                store.wake()
                if store.access == .granted && prefs.showWeather && !store.isDemo {
                    Task { await weather.refresh() }
                }
            case .background:
                if prefs.morningSummary || prefs.eventAlerts { MorningSummary.planRefresh() }
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
            store.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            store.wake()
        }
        .onOpenURL { url in
            // Widgets open skicalendar://day/<seconds> or skicalendar://new
            if url.host() == "new" {
                router.sheet = .new(nil, hasTime: false)
            } else if let seconds = Double(url.lastPathComponent) {
                router.sheet = .day(Cal.day(Date(timeIntervalSince1970: seconds)))
            }
        }
    }

    /// Lets the automatic screenshots start on a given screen: -screen week
    private func openRequestedScreen() {
        guard store.isDemo, let name = UserDefaults.standard.string(forKey: "screen") else { return }
        switch name {
        case "new": router.sheet = .new(nil, hasTime: false)
        case "settings": router.sheet = .settings
        case "focus": router.screen = .month
        case "cards": router.screen = .week
        default: router.screen = Screen(rawValue: name) ?? .days
        }
    }
}

struct MainTabs: View {
    @Environment(Router.self) private var router

    /// Tapping the tab you're already on goes back to today.
    private var selection: Binding<Screen> {
        Binding {
            router.screen
        } set: { new in
            if new == router.screen { router.goToToday() } else { router.screen = new }
        }
    }

    var body: some View {
        @Bindable var router = router
        TabView(selection: selection) {
            Tab("Days", systemImage: "list.bullet.below.rectangle", value: Screen.days) {
                NavigationStack { DaysView().modifier(MainToolbar()) }
            }
            Tab("Month", systemImage: "calendar", value: Screen.month) {
                NavigationStack { MonthView().modifier(MainToolbar()) }
            }
            Tab("Week", systemImage: "rectangle.split.3x1", value: Screen.week) {
                NavigationStack { WeekView().modifier(MainToolbar()) }
            }
            Tab("Year", systemImage: "square.grid.3x3", value: Screen.year) {
                NavigationStack { YearView().modifier(MainToolbar()) }
            }
        }
        .sheet(item: $router.sheet) { sheet in
            SheetContent(sheet: sheet)
        }
    }
}

/// Standard toolbar buttons, so iPhone Duo can stack them down the side of the outer display.
struct MainToolbar: ViewModifier {
    @Environment(Router.self) private var router
    @Environment(Prefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var width

    /// The highlighted day where one is showing, otherwise today.
    private var newEventDay: Date? {
        width == .regular || router.screen == .month ? router.selectedDay : nil
    }

    func body(content: Content) -> some View {
        content
            .background { prefs.theme.background.ignoresSafeArea() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { router.sheet = .new(newEventDay, hasTime: false) } label: {
                        Label("New event", systemImage: "plus")
                    }
                    Button { router.goToToday() } label: {
                        Label("Today", systemImage: "arrow.uturn.backward")
                    }
                    Button { router.sheet = .search } label: {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    Button { router.sheet = .settings } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
    }
}

struct SheetContent: View {
    let sheet: Sheet
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs

    var body: some View {
        Group {
            switch sheet {
            case .new(let date, let hasTime):
                EventEditor(
                    draft: Draft(
                        at: date, hasTime: hasTime, calendarID: store.defaultCalendarID,
                        minutes: prefs.defaultMinutes, alertBefore: prefs.defaultAlert
                    ),
                    original: nil
                )
            case .day(let day):
                DaySheet(day: day)
            case .event(let event):
                NavigationStack { EventDetail(event: event).modifier(CloseButton()) }
            case .search:
                SearchView()
            case .settings:
                SettingsView()
            }
        }
        .tint(prefs.theme.accent)
        .preferredColorScheme(prefs.theme.scheme)
    }
}

struct CloseButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Label("Close", systemImage: "xmark") }
            }
        }
    }
}

struct AccessView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs
    @Environment(\.openURL) private var openURL

    var body: some View {
        let theme = prefs.theme
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "calendar")
                .font(.system(size: 54))
                .foregroundStyle(theme.accent)
                .accessibilityHidden(true)
            Text("Your calendars, day by day")
                .font(.largeTitle.weight(.heavy))
                .fontWidth(.condensed)
            Text(store.access == .denied
                ? "Ski Calendar doesn't have full access to your calendars. Turn it on in Settings, under Calendars."
                : "Ski Calendar uses the calendars already on this iPhone: iCloud, Google, Outlook and any others you've added. Your events stay on your phone and in those accounts.")
                .foregroundStyle(theme.quiet)
            Button {
                if store.access == .denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } else {
                    Task { await store.requestAccess() }
                }
            } label: {
                Text(store.access == .denied ? "Open Settings" : "Connect my calendars")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(theme.onAccent)
            Spacer()
        }
        .foregroundStyle(theme.ink)
        .padding(24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { theme.background.ignoresSafeArea() }
    }
}
