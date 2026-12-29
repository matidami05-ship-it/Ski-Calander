import SwiftUI

struct SearchView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs
    @State private var text = ""
    @State private var isActive = true

    var body: some View {
        let theme = prefs.theme
        let found = store.search(text)
        let upcoming = found.filter { $0.end >= store.today }
        let past = Array(found.filter { $0.end < store.today }.reversed())
        NavigationStack {
            List {
                section("Coming up", upcoming)
                section("Past", past)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background { theme.background.ignoresSafeArea() }
            .overlay {
                if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView(
                        "Search your events", systemImage: "magnifyingglass",
                        description: Text("Titles, places, notes and calendar names, from the past two years to the next two.")
                    )
                } else if found.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .searchable(text: $text, isPresented: $isActive, prompt: "Events")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: CalEvent.self) { EventDetail(event: $0) }
            .modifier(CloseButton())
        }
        .onAppear {
            for year in [-2, 2] { store.ensure(Cal.add(year, .year, to: store.today)) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ events: [CalEvent]) -> some View {
        if !events.isEmpty {
            Section(title) {
                ForEach(events.prefix(200)) { event in
                    NavigationLink(value: event) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(prefs.theme.accent)
                            EventLine(event: event, day: Cal.day(event.start))
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
        }
    }
}
