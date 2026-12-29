import SwiftUI

struct MonthView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Prefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var width
    @AppStorage("monthMode") private var savedMode = "grid"
    @State private var visible: Date? = Cal.startOfMonth(Date())

    /// The automatic screenshots pick the mode with -screen focus.
    private var mode: String {
        store.isDemo && UserDefaults.standard.string(forKey: "screen") == "focus" ? "focus" : savedMode
    }

    private var months: [Date] {
        let first = Cal.add(-36, .month, to: Cal.startOfMonth(store.today))
        return Cal.series(from: first, count: 97, .month)
    }

    var body: some View {
        let shown = visible ?? router.month
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ScreenTitle(
                    title: shown.formatted(.dateTime.month(.wide)),
                    subtitle: shown.formatted(.dateTime.year())
                ) {
                    Picker("View", selection: $savedMode) {
                        Image(systemName: "square.grid.3x2").accessibilityLabel("Events").tag("grid")
                        Image(systemName: "circle.grid.3x3.fill").accessibilityLabel("How busy").tag("focus")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 96)
                }
                WeekdayHeader()
                if mode == "focus" { focus } else { grid }
            }
            .frame(maxWidth: .infinity)
            if width == .regular {
                Rectangle().fill(prefs.theme.line).frame(width: 1).ignoresSafeArea()
                DayContent(day: router.selectedDay) { router.sheet = .event($0) }
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear { visible = router.month }
        .onChange(of: router.month) { _, new in visible = new }
        .onChange(of: router.todayTaps) {
            withAnimation { visible = Cal.startOfMonth(store.today) }
        }
        .onChange(of: visible) { _, new in
            guard let new else { return }
            store.ensure(new)
            router.month = new
        }
    }

    private func open(_ day: Date) {
        router.selectedDay = day
        if width != .regular { router.sheet = .day(day) }
    }

    // MARK: Events in a grid, months running down the screen

    private var grid: some View {
        GeometryReader { proxy in
            let cell = max(72, (proxy.size.height - 40) / 6)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(months, id: \.self) { month in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(month.formatted(.dateTime.month(.wide).year()))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(prefs.theme.accent)
                                .padding(.leading, 6)
                            ForEach(Array(Cal.weeks(inMonth: month).enumerated()), id: \.offset) { _, week in
                                gridWeek(week, height: cell)
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 6)
            }
            .scrollPosition(id: $visible, anchor: .top)
        }
    }

    private func gridWeek(_ week: [Date?], height: CGFloat) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                if let day = week[index] {
                    Button { open(day) } label: {
                        MonthCell(day: day, height: height, isSelected: width == .regular && day == router.selectedDay)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(maxWidth: .infinity).frame(height: height)
                }
            }
        }
    }

    private func busyWeek(_ week: [Date?]) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                if let day = week[index] {
                    Button { router.selectedDay = day } label: {
                        BusyCircle(day: day, isSelected: day == router.selectedDay)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                } else {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 44)
                }
            }
        }
    }

    // MARK: One month at a time, shaded by how busy each day is

    private var focus: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(months, id: \.self) { month in
                        VStack(spacing: 6) {
                            ForEach(Array(Cal.weeks(inMonth: month).enumerated()), id: \.offset) { _, week in
                                busyWeek(week)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $visible)
            .frame(height: 300)

            if width != .regular {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        let events = store.events(on: router.selectedDay)
                        Text(router.selectedDay.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.headline)
                            .foregroundStyle(prefs.theme.accent)
                        if events.isEmpty {
                            Text("Nothing planned").foregroundStyle(prefs.theme.quiet)
                        }
                        ForEach(events) { event in
                            Button { router.sheet = .event(event) } label: {
                                EventLine(event: event, day: router.selectedDay)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.top, 6)
    }
}

struct WeekdayHeader: View {
    @Environment(Prefs.self) private var prefs

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Cal.week(of: Date()), id: \.self) { day in
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(prefs.theme.quiet)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
        .accessibilityHidden(true)
    }
}

struct MonthCell: View {
    let day: Date
    let height: CGFloat
    var isSelected = false
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs

    var body: some View {
        let theme = prefs.theme
        let events = store.events(on: day)
        let isToday = day == store.today
        let room = max(1, Int((height - 30) / 15))
        let shown = events.count > room ? room - 1 : events.count
        VStack(alignment: .leading, spacing: 2) {
            Text(day.formatted(.dateTime.day()))
                .font(.footnote.weight(isToday ? .heavy : .semibold))
                .monospacedDigit()
                .foregroundStyle(isToday ? theme.onAccent : theme.ink)
                .frame(minWidth: 22, minHeight: 22)
                .background { if isToday { Circle().fill(theme.accent) } }
            ForEach(events.prefix(shown)) { event in
                HStack(spacing: 3) {
                    Capsule().fill(event.color).frame(width: 3, height: 10)
                    Text(event.title)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(theme.ink)
                }
                .frame(height: 13)
            }
            if events.count > shown {
                Text("+\(events.count - shown)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.card.opacity(isToday ? 1 : Cal.isWeekend(day) ? 0.28 : 0.55))
        }
        .overlay {
            if isSelected { RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(theme.accent, lineWidth: 2) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(events.count) events")
    }
}

struct BusyCircle: View {
    let day: Date
    let isSelected: Bool
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs

    var body: some View {
        let theme = prefs.theme
        let events = store.events(on: day)
        let load = dayLoad(events, on: day)
        let isToday = day == store.today
        VStack(spacing: 2) {
            Text(day.formatted(.dateTime.day()))
                .font(.body.weight(isToday ? .heavy : .medium))
                .monospacedDigit()
                .foregroundStyle(load > 0.6 ? theme.onAccent : isToday ? theme.accent : theme.ink)
                .frame(width: 38, height: 38)
                .background { Circle().fill(theme.accent.opacity(load)) }
                .overlay { if isSelected { Circle().stroke(theme.ink, lineWidth: 2) } }
            Circle()
                .fill(events.first(where: \.isAllDay)?.color ?? .clear)
                .frame(width: 4, height: 4)
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(events.count) events")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
