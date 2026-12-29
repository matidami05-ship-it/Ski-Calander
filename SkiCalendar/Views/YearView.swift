import SwiftUI

/// Twelve small months, shaded by how busy each day is. Tap a month to open it.
struct YearView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(Prefs.self) private var prefs
    @Environment(\.horizontalSizeClass) private var width
    @State private var year = Cal.current.component(.year, from: Date())

    var body: some View {
        VStack(spacing: 0) {
            ScreenTitle(title: String(year), subtitle: "") {
                HStack(spacing: 4) {
                    Button { year -= 1 } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 36)
                    }
                    .accessibilityLabel("Previous year")
                    Button { year += 1 } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 36)
                    }
                    .accessibilityLabel("Next year")
                }
                .font(.headline)
            }
            ScrollView {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: width == .regular ? 6 : 3)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(0..<12, id: \.self) { index in
                        let month = Cal.add(index, .month, to: Cal.startOfYear(year))
                        Button {
                            router.month = month
                            router.screen = .month
                        } label: {
                            MiniMonth(month: month)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
        }
        .onAppear { store.ensure(Cal.startOfYear(year)) }
        .onChange(of: year) { store.ensure(Cal.startOfYear(year)) }
        .onChange(of: router.todayTaps) { year = Cal.current.component(.year, from: store.today) }
    }
}

struct MiniMonth: View {
    let month: Date
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs

    var body: some View {
        let theme = prefs.theme
        let weeks = Cal.weeks(inMonth: month)
        let isCurrent = month == Cal.startOfMonth(store.today)
        VStack(alignment: .leading, spacing: 5) {
            Text(month.formatted(.dateTime.month(.abbreviated)))
                .font(.headline)
                .foregroundStyle(isCurrent ? theme.accent : theme.ink)
            VStack(spacing: 2) {
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { column in
                            square(row < weeks.count ? weeks[row][column] : nil)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(month.formatted(.dateTime.month(.wide).year()))
        .accessibilityHint("Opens the month")
    }

    @ViewBuilder
    private func square(_ day: Date?) -> some View {
        let theme = prefs.theme
        if let day {
            let events = store.events(on: day)
            let load = dayLoad(events, on: day)
            let isToday = day == store.today
            Text(day.formatted(.dateTime.day()))
                .font(.system(size: 9, weight: isToday ? .heavy : .medium))
                .minimumScaleFactor(0.6)
                .foregroundStyle(isToday || load > 0.6 ? theme.onAccent : events.isEmpty ? theme.quiet : theme.ink)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(isToday ? theme.accent : events.isEmpty ? theme.card.opacity(0.3) : theme.accent.opacity(max(0.22, load)))
                }
        } else {
            Color.clear.frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
        }
    }
}
