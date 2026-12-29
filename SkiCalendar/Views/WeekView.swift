import SwiftUI

struct WeekView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Prefs.self) private var prefs
    @AppStorage("weekMode") private var savedMode = "hours"
    @State private var visible: Date? = Cal.startOfWeek(Date())

    /// The automatic screenshots pick the mode with -screen cards.
    private var mode: String {
        store.isDemo && UserDefaults.standard.string(forKey: "screen") == "cards" ? "cards" : savedMode
    }

    private var weeks: [Date] {
        let first = Cal.startOfWeek(Cal.add(-52, .weekOfYear, to: store.today))
        return Cal.series(from: first, count: 157, .weekOfYear)
    }

    var body: some View {
        let shown = visible ?? Cal.startOfWeek(store.today)
        VStack(spacing: 0) {
            ScreenTitle(title: title(shown), subtitle: range(shown)) {
                Picker("View", selection: $savedMode) {
                    Image(systemName: "calendar.day.timeline.left").accessibilityLabel("Hours").tag("hours")
                    Image(systemName: "rectangle.grid.2x2").accessibilityLabel("Cards").tag("cards")
                }
                .pickerStyle(.segmented)
                .frame(width: 96)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(weeks, id: \.self) { week in
                        Group {
                            if mode == "cards" { WeekCards(week: week) } else { WeekHours(week: week) }
                        }
                        .containerRelativeFrame([.horizontal, .vertical])
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            .scrollPosition(id: $visible)
        }
        .onChange(of: router.todayTaps) {
            withAnimation { visible = Cal.startOfWeek(store.today) }
        }
        .onChange(of: visible) { _, new in
            if let new { store.ensure(Cal.add(6, .day, to: new)); store.ensure(new) }
        }
    }

    private func title(_ week: Date) -> String {
        let current = Cal.startOfWeek(store.today)
        if week == current { return "This week" }
        if week == Cal.add(1, .weekOfYear, to: current) { return "Next week" }
        if week == Cal.add(-1, .weekOfYear, to: current) { return "Last week" }
        return week.formatted(.dateTime.month(.wide))
    }

    private func range(_ week: Date) -> String {
        let last = Cal.add(6, .day, to: week)
        let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return "\(week.formatted(format)) – \(last.formatted(format))"
    }
}

struct WeekHours: View {
    let week: Date
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Prefs.self) private var prefs

    var body: some View {
        let theme = prefs.theme
        let days = Cal.week(of: week)
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(days, id: \.self) { day in
                    Button { router.sheet = .day(day) } label: { dayHeader(day) }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.leading, 46)
            .padding(.trailing, 6)
            .padding(.bottom, 6)

            Rectangle().fill(theme.line).frame(height: 1)

            ScrollViewReader { reader in
                ScrollView {
                    HourGrid(hourHeight: 46) {
                        HStack(spacing: 0) {
                            ForEach(days, id: \.self) { day in
                                HourColumn(
                                    day: day, events: store.events(on: day), hourHeight: 46,
                                    isTight: true, isToday: day == store.today,
                                    onEvent: { router.sheet = .event($0) },
                                    onEmpty: { router.sheet = .new($0, hasTime: true) }
                                )
                                .background(theme.card.opacity(day == store.today ? 0.5 : Cal.isWeekend(day) ? 0.2 : 0))
                            }
                        }
                    }
                    .padding(.trailing, 6)
                    .padding(.vertical, 8)
                }
                .onAppear { reader.scrollTo("hour7", anchor: .top) }
            }
        }
    }

    private func dayHeader(_ day: Date) -> some View {
        let theme = prefs.theme
        let isToday = day == store.today
        let allDay = store.events(on: day).filter(\.isAllDay)
        return VStack(spacing: 2) {
            Text(day.formatted(.dateTime.weekday(.abbreviated)))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.quiet)
            Text(day.formatted(.dateTime.day()))
                .font(.body.weight(.heavy))
                .fontWidth(.condensed)
                .foregroundStyle(isToday ? theme.onAccent : theme.ink)
                .frame(width: 28, height: 28)
                .background { if isToday { Circle().fill(theme.accent) } }
            ForEach(allDay.prefix(3)) { event in
                Text(event.title)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(theme.ink)
                    .padding(.horizontal, 2)
                    .frame(maxWidth: .infinity, minHeight: 14, alignment: .leading)
                    .background(event.color.opacity(0.4), in: RoundedRectangle(cornerRadius: 3))
                    .padding(.horizontal, 1)
            }
            if allDay.count > 3 {
                Text("+\(allDay.count - 3)").font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.accent)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(allDay.count) all-day events")
    }
}

struct WeekCards: View {
    let week: Date
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(WeatherModel.self) private var weather
    @Environment(Prefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        ScrollView {
            // An even number of columns keeps the iPhone Duo's fold between cards.
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: width == .regular ? 4 : 2)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Cal.week(of: week), id: \.self) { card($0) }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 24)
        }
    }

    private func card(_ day: Date) -> some View {
        let theme = prefs.theme
        let isToday = day == store.today
        let events = store.events(on: day)
        return VStack(alignment: .leading, spacing: 8) {
            Button { router.sheet = .day(day) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(day.formatted(.dateTime.day()))
                        .font(.title2.weight(.heavy))
                        .fontWidth(.condensed)
                    Text(day.formatted(.dateTime.weekday(.wide)))
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let forecast = weather.days[day] {
                        WeatherBadge(weather: forecast).foregroundStyle(theme.quiet)
                    }
                }
                .foregroundStyle(isToday ? theme.accent : theme.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ForEach(events.prefix(5)) { event in
                Button { router.sheet = .event(event) } label: { EventLine(event: event, day: day) }
                    .buttonStyle(.plain)
            }
            if events.count > 5 {
                Text("\(events.count - 5) more").font(.footnote).foregroundStyle(theme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .background(theme.card.opacity(isToday ? 1 : 0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
