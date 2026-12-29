import SwiftUI

struct EventDetail: View {
    let event: CalEvent
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var details = EventDetails()
    @State private var editing: Editing?
    @State private var asksDelete = false
    @State private var problem: String?

    private struct Editing: Identifiable {
        let id = UUID()
        let draft: Draft
        let original: CalEvent?
    }

    var body: some View {
        let theme = prefs.theme
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(event.calendarName).foregroundStyle(theme.quiet)
                    } icon: {
                        Circle().fill(event.color).frame(width: 12, height: 12)
                    }
                    .font(.subheadline)
                    Text(event.title)
                        .font(.largeTitle.weight(.heavy))
                        .fontWidth(.condensed)
                        .textSelection(.enabled)
                }

                VStack(alignment: .leading, spacing: 18) {
                    row("clock") {
                        Text(dateText).font(.body.weight(.medium))
                        if !event.isAllDay && !event.isMultiDay { Text(event.timeText).foregroundStyle(theme.quiet) }
                        if let repeats = details.repeats { Text(repeats).foregroundStyle(theme.quiet) }
                    }
                    if !event.location.isEmpty {
                        row("mappin.and.ellipse") {
                            Button { openPlace() } label: {
                                Text(event.location).multilineTextAlignment(.leading)
                            }
                            .foregroundStyle(theme.accent)
                            .accessibilityHint("Opens Maps")
                        }
                    }
                    if let url = event.url {
                        row("link") {
                            Link(url.absoluteString, destination: url).lineLimit(2).foregroundStyle(theme.accent)
                        }
                    }
                    if !details.alerts.isEmpty {
                        row("bell") { ForEach(details.alerts, id: \.self) { Text($0) } }
                    }
                    if !details.people.isEmpty {
                        row("person.2") {
                            ForEach(details.people) { person in
                                HStack {
                                    Text(person.name).lineLimit(1)
                                    Spacer()
                                    Label(person.status, systemImage: person.icon)
                                        .font(.footnote)
                                        .foregroundStyle(theme.quiet)
                                }
                            }
                        }
                    }
                    if !event.notes.isEmpty {
                        row("text.alignleft") { Text(event.notes).textSelection(.enabled) }
                    }
                }

                if event.needsReply {
                    // Apple only lets its own Calendar app answer invitations.
                    Button {
                        if let url = URL(string: "calshow:\(event.start.timeIntervalSinceReferenceDate)") { openURL(url) }
                    } label: {
                        Label("Reply in Calendar", systemImage: "envelope.badge").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .foregroundStyle(theme.ink)
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background { theme.background.ignoresSafeArea() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if event.isEditable {
                    Button { edit() } label: { Label("Edit", systemImage: "pencil") }
                }
                Button { duplicate() } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                if event.isEditable {
                    Button(role: .destructive) { asksDelete = true } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .onAppear { details = store.details(for: event) }
        .sheet(item: $editing) { item in
            EventEditor(draft: item.draft, original: item.original) { dismiss() }
                .tint(theme.accent)
                .preferredColorScheme(theme.scheme)
        }
        .confirmationDialog("Delete \(event.title)?", isPresented: $asksDelete, titleVisibility: .visible) {
            Button(event.isRecurring ? "Delete this event only" : "Delete event", role: .destructive) { delete(future: false) }
            if event.isRecurring {
                Button("Delete this and future events", role: .destructive) { delete(future: true) }
            }
        }
        .alert("Couldn't delete", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var dateText: String {
        let format = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day().year()
        guard event.isMultiDay else { return event.start.formatted(format) }
        if event.isAllDay { return "\(event.start.formatted(format)) – \(event.lastMoment.formatted(format))" }
        let full = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
        return "\(event.start.formatted(full)) – \(event.end.formatted(full))"
    }

    private func row<Content: View>(_ icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: icon)
                .foregroundStyle(prefs.theme.quiet)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func openPlace() {
        var components = URLComponents(string: "https://maps.apple.com/")!
        components.queryItems = [URLQueryItem(name: "q", value: event.location)]
        if let url = components.url { openURL(url) }
    }

    private func edit() {
        editing = Editing(draft: Draft(event, live: store.ekEvent(for: event)), original: event)
    }

    /// Opens a new event with the same details, ready for another day.
    private func duplicate() {
        var draft = Draft(event, live: store.ekEvent(for: event))
        draft.repeats = .never
        draft.repeatEnd = nil
        if !event.isEditable { draft.calendarID = store.defaultCalendarID }
        editing = Editing(draft: draft, original: nil)
    }

    private func delete(future: Bool) {
        do {
            try store.delete(event, future: future)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
