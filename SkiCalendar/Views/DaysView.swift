import SwiftUI

/// Every day in one continuous list. On the iPhone Duo's inner display the chosen day opens beside it.
struct DaysView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Prefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var width
    @State private var top: Date? = Cal.day(Date())

    private var days: [Date] {
        let first = Cal.startOfMonth(Cal.add(-2, .month, to: store.today))
        return Cal.series(from: first, count: 500, .day)
    }

    var body: some View {
        HStack(spacing: 0) {
            list.frame(maxWidth: .infinity)
            if width == .regular {
                Rectangle().fill(prefs.theme.line).frame(width: 1).ignoresSafeArea()
                DayContent(day: router.selectedDay) { router.sheet = .event($0) }
                    .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: router.todayTaps) {
            withAnimation { top = store.today }
        }
    }

    private var list: some View {
        let shown = top ?? store.today
        return VStack(spacing: 0) {
            ScreenTitle(
                title: shown.formatted(.dateTime.month(.wide)),
                subtitle: shown.formatted(.dateTime.year())
            )
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(days, id: \.self) { day in
                        Button { open(day) } label: {
                            DayRow(day: day, isSelected: width == .regular && day == router.selectedDay)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 10)
                .padding(.bottom, 24)
            }
            .scrollPosition(id: $top, anchor: .top)
        }
    }

    private func open(_ day: Date) {
        router.selectedDay = day
        if width != .regular { router.sheet = .day(day) }
    }
}

struct DayRow: View {
    let day: Date
    var isSelected = false
    @Environment(CalendarStore.self) private var store
    @Environment(WeatherModel.self) private var weather
    @Environment(Prefs.self) private var prefs

    var body: some View {
        let theme = prefs.theme
        let events = store.events(on: day)
        let isToday = day == store.today
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isToday ? theme.accent : theme.quiet)
                Text(day.formatted(.dateTime.day()))
                    .font(.title.weight(.heavy))
                    .fontWidth(.condensed)
                    .foregroundStyle(isToday ? theme.accent : theme.ink)
                if let forecast = weather.days[day] {
                    WeatherBadge(weather: forecast)
                        .foregroundStyle(theme.quiet)
                        .padding(.top, 2)
                }
            }
            .frame(width: 62)

            VStack(alignment: .leading, spacing: 8) {
                if events.isEmpty {
                    Text(isToday ? "Nothing planned today" : " ")
                        .font(.subheadline)
                        .foregroundStyle(theme.quiet)
                        .padding(.top, 10)
                }
                ForEach(events.prefix(4)) { EventLine(event: $0, day: day) }
                if events.count > 4 {
                    Text("\(events.count - 4) more")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(theme.accent)
                }
                if events.contains(where: { !$0.isAllDay }) || isToday {
                    DayStrip(events: events, day: day, isToday: isToday)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.card.opacity(isToday || isSelected ? 1 : events.isEmpty ? 0.18 : 0.5))
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(theme.accent, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
        .padding(.top, day == Cal.startOfWeek(day) ? 10 : 0)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the day")
    }
}

/// One day in full: weather, all-day events and the hours.
struct DayContent: View {
    let day: Date
    let onEvent: (CalEvent) -> Void
    @Environment(CalendarStore.self) private var store
    @Environment(WeatherModel.self) private var weather
    @Environment(Prefs.self) private var prefs
    @State private var newEventTime: NewTime?

    private struct NewTime: Identifiable {
        let date: Date
        var id: Date { date }
    }

    var body: some View {
        let theme = prefs.theme
        let events = store.events(on: day)
        let allDay = events.filter(\.isAllDay)
        VStack(spacing: 0) {
            ScreenTitle(
                title: day == store.today ? "Today" : day.formatted(.dateTime.weekday(.wide)),
                subtitle: day.formatted(.dateTime.month(.abbreviated).day())
            )
            if let forecast = weather.days[day] { weatherLine(forecast) }
            if !allDay.isEmpty {
                VStack(spacing: 6) {
                    ForEach(allDay) { event in
                        Button { onEvent(event) } label: {
                            EventBlock(event: event, showsTime: false).frame(height: 36)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }
            ScrollViewReader { reader in
                ScrollView {
                    HourGrid(hourHeight: 58) {
                        HourColumn(
                            day: day, events: events, hourHeight: 58, isToday: day == store.today,
                            onEvent: onEvent,
                            onEmpty: { newEventTime = NewTime(date: $0) }
                        )
                    }
                    .padding(.trailing, 12)
                    .padding(.vertical, 10)
                }
                .onAppear { reader.scrollTo("hour\(firstHour(events))", anchor: .top) }
                .onChange(of: day) { reader.scrollTo("hour\(firstHour(store.events(on: day)))", anchor: .top) }
            }
        }
        .foregroundStyle(theme.ink)
        .onAppear { store.ensure(day) }
        .sheet(item: $newEventTime) { time in
            SheetContent(sheet: .new(time.date, hasTime: true))
        }
    }

    private func firstHour(_ events: [CalEvent]) -> Int {
        if day == store.today { return max(0, Cal.current.component(.hour, from: Date()) - 1) }
        guard let first = events.first(where: { !$0.isAllDay }) else { return 8 }
        return first.start < day ? 0 : max(0, Cal.current.component(.hour, from: first.start) - 1)
    }

    private func weatherLine(_ forecast: DayWeather) -> some View {
        HStack(spacing: 12) {
            Label {
                Text("\(forecast.summary), \(forecast.highText) / \(forecast.lowText)")
            } icon: {
                Image(systemName: forecast.icon).symbolRenderingMode(.multicolor)
            }
            if forecast.rain > 0 { Label("\(forecast.rain)%", systemImage: "drop") }
            Spacer(minLength: 0)
            Label(forecast.sunset, systemImage: "sunset")
        }
        .font(.footnote)
        .foregroundStyle(prefs.theme.quiet)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

/// A day opened from the list, month or week. The arrows move between days.
struct DaySheet: View {
    @State var day: Date
    @State private var path: [CalEvent] = []
    @Environment(Prefs.self) private var prefs

    var body: some View {
        NavigationStack(path: $path) {
            DayContent(day: day) { path.append($0) }
                .background { prefs.theme.background.ignoresSafeArea() }
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .navigationDestination(for: CalEvent.self) { EventDetail(event: $0) }
                .modifier(CloseButton())
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { day = Cal.add(-1, .day, to: day) } label: {
                            Label("Previous day", systemImage: "chevron.left")
                        }
                        Button { day = Cal.add(1, .day, to: day) } label: {
                            Label("Next day", systemImage: "chevron.right")
                        }
                    }
                }
        }
    }
}
