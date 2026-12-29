import SwiftUI

/// The big title at the top of each screen.
struct ScreenTitle<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing
    @Environment(Prefs.self) private var prefs

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.largeTitle.weight(.heavy))
                    .fontWidth(.condensed)
                    .foregroundStyle(prefs.theme.ink)
                Text(subtitle)
                    .font(.title3)
                    .fontWidth(.condensed)
                    .foregroundStyle(prefs.theme.quiet)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

extension ScreenTitle where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// An event as one line: color, title, time and place.
struct EventLine: View {
    let event: CalEvent
    let day: Date
    @Environment(Prefs.self) private var prefs

    var body: some View {
        HStack(spacing: 10) {
            Capsule().fill(event.color).frame(width: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(prefs.theme.ink)
                    .lineLimit(1)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(prefs.theme.quiet)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if event.needsReply {
                Image(systemName: "envelope.badge")
                    .foregroundStyle(prefs.theme.accent)
                    .accessibilityLabel("Needs a reply")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let time = event.timeText(on: day)
        return event.location.isEmpty ? time : "\(time), \(event.location.components(separatedBy: "\n")[0])"
    }
}

/// The whole day as one thin line, with each event where it falls between midnight and midnight.
struct DayStrip: View {
    let events: [CalEvent]
    let day: Date
    var isToday = false
    @Environment(Prefs.self) private var prefs

    var body: some View {
        let track = prefs.theme.line
        let now = prefs.theme.accent
        Canvas { context, size in
            func x(_ minutes: Double) -> CGFloat { size.width * min(1, max(0, minutes / 1440)) }
            context.fill(
                Path(roundedRect: CGRect(x: 0, y: size.height / 2 - 1.5, width: size.width, height: 3), cornerRadius: 1.5),
                with: .color(track)
            )
            for event in events where !event.isAllDay {
                let from = x(Cal.minutes(event.start, from: day))
                let to = max(from + 5, x(Cal.minutes(event.end, from: day)))
                let bar = CGRect(x: from, y: size.height / 2 - 2.5, width: to - from, height: 5)
                context.fill(Path(roundedRect: bar, cornerRadius: 2.5), with: .color(event.color))
            }
            if isToday {
                let place = x(Cal.minutes(Date(), from: day))
                context.fill(Path(CGRect(x: place - 1, y: 0, width: 2, height: size.height)), with: .color(now))
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

struct WeatherBadge: View {
    let weather: DayWeather

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: weather.icon).symbolRenderingMode(.multicolor)
            Text(weather.highText)
            if weather.rain >= 30 {
                Text("\(weather.rain)%").opacity(0.75)
            }
        }
        .font(.footnote.weight(.medium))
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weather.summary), high \(weather.highText), \(weather.rain) percent chance of rain or snow")
    }
}

// MARK: - Hour grid

struct PlacedEvent: Identifiable {
    let event: CalEvent
    let from: Double
    let to: Double
    var column = 0
    var columns = 1
    var id: String { event.id }

    /// Puts overlapping events side by side.
    static func place(_ events: [CalEvent], on day: Date) -> [PlacedEvent] {
        let items = events
            .filter { !$0.isAllDay }
            .map { event -> PlacedEvent in
                let from: Double = min(1410.0, max(0.0, Cal.minutes(event.start, from: day)))
                let to: Double = min(1440.0, Cal.minutes(event.end, from: day))
                return PlacedEvent(event: event, from: from, to: max(from + 30.0, to))
            }
            .sorted { (a: PlacedEvent, b: PlacedEvent) -> Bool in
                if a.from == b.from { return a.to > b.to }
                return a.from < b.from
            }

        var result: [PlacedEvent] = []
        var group: [PlacedEvent] = []
        var columnEnds: [Double] = []
        var groupEnd = 0.0

        func closeGroup() {
            for var item in group {
                item.columns = max(1, columnEnds.count)
                result.append(item)
            }
            group = []
            columnEnds = []
        }

        for var item in items {
            if item.from >= groupEnd { closeGroup() }
            if let free = columnEnds.firstIndex(where: { $0 <= item.from }) {
                item.column = free
                columnEnds[free] = item.to
            } else {
                item.column = columnEnds.count
                columnEnds.append(item.to)
            }
            group.append(item)
            groupEnd = group.map(\.to).max() ?? item.to
        }
        closeGroup()
        return result
    }
}

/// One day's timed events against the hours. Tap an empty hour to add an event there.
struct HourColumn: View {
    let day: Date
    let events: [CalEvent]
    let hourHeight: CGFloat
    var isTight = false
    var isToday = false
    let onEvent: (CalEvent) -> Void
    let onEmpty: (Date) -> Void
    @Environment(Prefs.self) private var prefs

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { point in
                        let hour = min(23, max(0, Int(point.y / hourHeight)))
                        onEmpty(Cal.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day)
                    }
                    .accessibilityHidden(true)
                ForEach(PlacedEvent.place(events, on: day)) { item in
                    block(item, width: proxy.size.width)
                }
                if isToday {
                    TimelineView(.everyMinute) { context in
                        Rectangle()
                            .fill(prefs.theme.accent)
                            .frame(height: 2)
                            .offset(y: position(Cal.minutes(context.date, from: day)) - 1)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
        .frame(height: hourHeight * 24)
    }

    private func position(_ minutes: Double) -> CGFloat {
        CGFloat(minutes / 60.0) * hourHeight
    }

    private func block(_ item: PlacedEvent, width: CGFloat) -> some View {
        let columnWidth: CGFloat = width / CGFloat(item.columns)
        let height: CGFloat = position(item.to - item.from)
        let left: CGFloat = CGFloat(item.column) * columnWidth + 1
        let top: CGFloat = position(item.from) + 1
        return Button { onEvent(item.event) } label: {
            EventBlock(event: item.event, isTight: isTight, showsTime: height > 38)
        }
        .buttonStyle(.plain)
        .frame(width: max(4, columnWidth - 3), height: max(12, height - 2))
        .offset(x: left, y: top)
    }
}

struct EventBlock: View {
    let event: CalEvent
    var isTight = false
    var showsTime = true
    @Environment(Prefs.self) private var prefs

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(event.color).frame(width: isTight ? 3 : 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(isTight ? .caption2.weight(.semibold) : .subheadline.weight(.semibold))
                    .lineLimit(isTight ? 4 : 2)
                if showsTime && !isTight {
                    Text(event.location.isEmpty ? event.timeText : "\(event.timeText), \(event.location)")
                        .font(.caption)
                        .foregroundStyle(prefs.theme.quiet)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, isTight ? 3 : 8)
            .padding(.vertical, isTight ? 2 : 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(prefs.theme.ink)
        .background {
            prefs.theme.card.overlay(event.color.opacity(0.3))
        }
        .clipShape(RoundedRectangle(cornerRadius: isTight ? 4 : 8, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(event.title), \(event.timeText)")
    }
}

/// Hour labels and lines behind one or more hour columns.
struct HourGrid<Columns: View>: View {
    let hourHeight: CGFloat
    @ViewBuilder var columns: Columns
    @Environment(Prefs.self) private var prefs

    static var labelWidth: CGFloat { 46 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { hour in
                    HStack(alignment: .top, spacing: 6) {
                        Text(label(hour))
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(prefs.theme.quiet)
                            .frame(width: Self.labelWidth - 6, alignment: .trailing)
                            .offset(y: -6)
                            .opacity(hour == 0 ? 0 : 1)
                        Rectangle().fill(prefs.theme.line).frame(height: 1)
                    }
                    .frame(height: hourHeight, alignment: .top)
                    .id("hour\(hour)")
                }
            }
            .accessibilityHidden(true)
            columns.padding(.leading, Self.labelWidth)
        }
    }

    private func label(_ hour: Int) -> String {
        let date = Cal.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(.dateTime.hour())
    }
}
