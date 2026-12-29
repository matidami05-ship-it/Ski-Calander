import EventKit
import SwiftUI
import WidgetKit

struct CalendarEntry: TimelineEntry {
    let date: Date
    let days: [Date: [CalEvent]]
    let theme: Theme
    let hasAccess: Bool

    var today: Date { Cal.day(date) }

    /// What's left today, then the following days.
    var upNext: [(day: Date, events: [CalEvent])] {
        (0..<14).compactMap { offset in
            let day = Cal.add(offset, .day, to: today)
            let events = (days[day] ?? []).filter { $0.isAllDay || $0.end > date }
            return events.isEmpty ? nil : (day: day, events: events)
        }
    }

    static func load(at date: Date) -> CalendarEntry {
        let prefs = Prefs()
        guard EventReader.hasAccess else {
            return CalendarEntry(date: date, days: [:], theme: prefs.theme, hasAccess: false)
        }
        let from = Cal.startOfMonth(date)
        let to = Cal.add(2, .month, to: from)
        let events = EventReader.events(
            in: EKEventStore(), from: from, to: to, hidden: prefs.hidden, merge: prefs.mergeDuplicates
        )
        return CalendarEntry(
            date: date, days: EventReader.byDay(events, from: from, to: to), theme: prefs.theme, hasAccess: true
        )
    }
}

struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry {
        CalendarEntry(date: Date(), days: [:], theme: Prefs().theme, hasAccess: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) {
        completion(.load(at: Date()))
    }

    /// One entry now and one each time something ends today, then a fresh start after midnight.
    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let now = Date()
        let first = CalendarEntry.load(at: now)
        let midnight = Cal.add(1, .day, to: Cal.day(now))
        let ends = Set((first.days[Cal.day(now)] ?? []).filter { !$0.isAllDay }.map(\.end))
            .filter { $0 > now && $0 < midnight }
            .sorted()
        var entries = [first]
        for moment in ends.prefix(20) + [midnight] {
            entries.append(CalendarEntry(date: moment, days: first.days, theme: first.theme, hasAccess: first.hasAccess))
        }
        completion(Timeline(entries: entries, policy: .after(min(midnight.addingTimeInterval(60), now.addingTimeInterval(7200)))))
    }
}

// MARK: - Up next

struct UpNextView: View {
    let entry: CalendarEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) { entry.theme.background }
            .widgetURL(URL(string: "skicalendar://day/\(Int(entry.today.timeIntervalSince1970))"))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            if let next = entry.upNext.first?.events.first {
                Text(next.isAllDay ? next.title : "\(next.start.formatted(date: .omitted, time: .shortened)) \(next.title)")
            } else {
                Text("Nothing planned")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if let group = entry.upNext.first {
                    Text(name(group.day)).font(.caption.weight(.semibold)).widgetAccentable()
                    ForEach(group.events.prefix(2)) { event in
                        Text(event.isAllDay ? event.title : "\(event.start.formatted(date: .omitted, time: .shortened)) \(event.title)")
                            .font(.footnote)
                            .lineLimit(1)
                    }
                } else {
                    Text("Nothing planned")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 6) {
                dateBlock
                list(limit: 2)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading) {
                    dateBlock
                    Spacer(minLength: 0)
                }
                list(limit: 4)
                Spacer(minLength: 0)
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                dateBlock
                list(limit: 9)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var dateBlock: some View {
        VStack(alignment: .leading, spacing: -2) {
            Text(entry.date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(entry.theme.accent)
            Text(entry.date.formatted(.dateTime.day()))
                .font(.system(size: 38, weight: .heavy))
                .fontWidth(.condensed)
                .foregroundStyle(entry.theme.ink)
        }
    }

    private struct Line: Identifiable {
        let id: String
        let heading: String?
        let event: CalEvent
    }

    private func lines(_ limit: Int) -> [Line] {
        var result: [Line] = []
        for group in entry.upNext {
            for (index, event) in group.events.enumerated() where result.count < limit {
                let heading = index == 0 && group.day != entry.today ? name(group.day) : nil
                result.append(Line(id: "\(event.id)\(group.day)", heading: heading, event: event))
            }
        }
        return result
    }

    @ViewBuilder
    private func list(limit: Int) -> some View {
        let items = lines(limit)
        VStack(alignment: .leading, spacing: 5) {
            if !entry.hasAccess {
                Text("Open Ski Calendar to connect your calendars").font(.footnote).foregroundStyle(entry.theme.quiet)
            } else if items.isEmpty {
                Text("Nothing planned").font(.footnote).foregroundStyle(entry.theme.quiet)
            }
            ForEach(items) { line in
                if let heading = line.heading {
                    Text(heading).font(.caption2.weight(.semibold)).foregroundStyle(entry.theme.accent)
                }
                HStack(spacing: 6) {
                    Capsule().fill(line.event.color).frame(width: 3, height: 14)
                    Text(line.event.title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(entry.theme.ink)
                        .lineLimit(1)
                    if family != .systemSmall && !line.event.isAllDay {
                        Text(line.event.start.formatted(date: .omitted, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(entry.theme.quiet)
                            .fixedSize()
                    }
                }
            }
        }
    }

    private func name(_ day: Date) -> String {
        if day == entry.today { return "Today" }
        if day == Cal.add(1, .day, to: entry.today) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

struct UpNextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UpNext", provider: CalendarProvider()) { UpNextView(entry: $0) }
            .configurationDisplayName("Up next")
            .description("Today's date and what's coming.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Month

struct MonthWidgetView: View {
    let entry: CalendarEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let theme = entry.theme
        let isSmall = family == .systemSmall
        VStack(alignment: .leading, spacing: isSmall ? 3 : 8) {
            Text(entry.date.formatted(.dateTime.month(.wide)))
                .font(isSmall ? .subheadline.weight(.heavy) : .title2.weight(.heavy))
                .fontWidth(.condensed)
                .foregroundStyle(theme.accent)
            VStack(spacing: isSmall ? 1 : 4) {
                ForEach(Array(Cal.weeks(inMonth: entry.date).enumerated()), id: \.offset) { _, week in
                    HStack(spacing: isSmall ? 1 : 4) {
                        ForEach(0..<7, id: \.self) { index in
                            cell(week[index], isSmall: isSmall)
                        }
                    }
                }
            }
        }
        .containerBackground(for: .widget) { theme.background }
        .widgetURL(URL(string: "skicalendar://day/\(Int(entry.today.timeIntervalSince1970))"))
    }

    @ViewBuilder
    private func cell(_ day: Date?, isSmall: Bool) -> some View {
        let theme = entry.theme
        if let day {
            let events = entry.days[day] ?? []
            let load = dayLoad(events, on: day)
            let isToday = day == entry.today
            Text(day.formatted(.dateTime.day()))
                .font(.system(size: isSmall ? 10 : 15, weight: isToday ? .heavy : .medium))
                .foregroundStyle(isToday || load > 0.6 ? theme.onAccent : theme.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: isSmall ? 4 : 8)
                        .fill(isToday ? theme.accent : events.isEmpty ? theme.card.opacity(0.35) : theme.accent.opacity(max(0.22, load)))
                }
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Month", provider: CalendarProvider()) { MonthWidgetView(entry: $0) }
            .configurationDisplayName("Month")
            .description("The month, shaded by how busy each day is.")
            .supportedFamilies([.systemSmall, .systemLarge])
    }
}

@main
struct SkiCalendarWidgets: WidgetBundle {
    var body: some Widget {
        UpNextWidget()
        MonthWidget()
    }
}
