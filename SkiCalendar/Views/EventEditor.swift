import SwiftUI

/// Adds or changes an event. For a new one, typing "Dinner with Sam Friday 6pm" fills in the rest.
struct EventEditor: View {
    @State var draft: Draft
    let original: CalEvent?
    /// Called after saving, so the screen underneath can close too.
    var onSaved: () -> Void = {}

    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var base: Draft?
    @State private var changedWhen = false
    @State private var changedPlace = false
    @State private var asksWhich = false
    @State private var problem: String?
    @FocusState private var isTyping: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if original == nil {
                        TextField("Dinner with Sam Friday 6pm", text: $text, axis: .vertical)
                            .font(.title3.weight(.semibold))
                            .focused($isTyping)
                            .onChange(of: text) { readText() }
                        if !text.isEmpty && draft.title != text.trimmingCharacters(in: .whitespaces) {
                            LabeledContent("Title", value: draft.title)
                        }
                    } else {
                        TextField("Title", text: $draft.title, axis: .vertical)
                            .font(.title3.weight(.semibold))
                    }
                } footer: {
                    if original == nil {
                        Text("Type the day, time, place or \"every week\" and the fields below fill in.")
                    }
                }

                Section {
                    Toggle("All day", isOn: allDay)
                    DatePicker("Starts", selection: start, displayedComponents: parts)
                    DatePicker("Ends", selection: end, in: draft.start..., displayedComponents: parts)
                    Picker("Repeats", selection: repeats) {
                        ForEach(Repeats.allCases.filter { $0 != .custom || draft.repeats == .custom }) {
                            Text($0.title).tag($0)
                        }
                    }
                    if draft.repeats != .never && draft.repeats != .custom {
                        Toggle("Stop repeating", isOn: hasRepeatEnd)
                        if let last = draft.repeatEnd {
                            DatePicker("Last day", selection: Binding {
                                last
                            } set: {
                                draft.repeatEnd = $0
                                draft.repeatChanged = true
                            }, in: draft.start..., displayedComponents: .date)
                        }
                    }
                }

                Section {
                    Picker("Calendar", selection: $draft.calendarID) {
                        ForEach(store.editableCalendars) { calendar in
                            Label {
                                Text(calendar.name)
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(calendar.color)
                            }
                            .tag(calendar.id)
                        }
                    }
                    Picker("Alert", selection: alert) {
                        Text("None").tag(Int?.none)
                        ForEach(alertChoices, id: \.self) { seconds in
                            Text(Draft.alertTitle(seconds, allDay: draft.isAllDay)).tag(Int?.some(seconds))
                        }
                    }
                }

                Section {
                    TextField("Place", text: Binding {
                        draft.location
                    } set: {
                        draft.location = $0
                        changedPlace = true
                    })
                    .textContentType(.fullStreetAddress)
                    TextField("Link", text: $draft.link)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(3...10)
                }
            }
            .navigationTitle(original == nil ? "New event" : "Edit event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Cancel", systemImage: "xmark") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { startSaving() } label: { Label("Save", systemImage: "checkmark") }
                        .disabled(draft.title.isEmpty)
                }
            }
            .confirmationDialog("This event repeats", isPresented: $asksWhich, titleVisibility: .visible) {
                Button("Change this event only") { save(future: false) }
                Button("Change this and future events") { save(future: true) }
            }
            .alert("Couldn't save", isPresented: hasProblem) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
        }
        .onAppear {
            if base == nil {
                base = draft
                isTyping = original == nil && !store.isDemo
            }
        }
    }

    // MARK: Fields

    private var parts: DatePickerComponents { draft.isAllDay ? .date : [.date, .hourAndMinute] }

    private var alertChoices: [Int] {
        var choices = draft.isAllDay ? Draft.allDayAlerts : Draft.timedAlerts
        if let alert = draft.alert, !choices.contains(alert) { choices.append(alert) }
        return choices
    }

    private var allDay: Binding<Bool> {
        Binding {
            draft.isAllDay
        } set: { new in
            changedWhen = true
            setAllDay(new)
        }
    }

    private var start: Binding<Date> {
        Binding {
            draft.start
        } set: { new in
            changedWhen = true
            let length = draft.end.timeIntervalSince(draft.start)
            draft.start = new
            draft.end = new.addingTimeInterval(max(0, length))
        }
    }

    private var end: Binding<Date> {
        Binding {
            draft.end
        } set: { new in
            changedWhen = true
            draft.end = new
        }
    }

    private var repeats: Binding<Repeats> {
        Binding {
            draft.repeats
        } set: { new in
            draft.repeats = new
            draft.repeatChanged = true
            if new == .never { draft.repeatEnd = nil }
        }
    }

    private var hasRepeatEnd: Binding<Bool> {
        Binding {
            draft.repeatEnd != nil
        } set: { new in
            draft.repeatEnd = new ? Cal.add(3, .month, to: draft.start) : nil
            draft.repeatChanged = true
        }
    }

    private var alert: Binding<Int?> {
        Binding {
            draft.alert
        } set: { new in
            draft.alert = new
            draft.alertChanged = true
        }
    }

    private var hasProblem: Binding<Bool> {
        Binding { problem != nil } set: { if !$0 { problem = nil } }
    }

    /// All-day alerts are counted from midnight, so switching picks a sensible one of the other kind.
    private func setAllDay(_ new: Bool) {
        guard new != draft.isAllDay else { return }
        draft.isAllDay = new
        if draft.alert != nil {
            draft.alert = new ? Draft.allDayAlerts[0] : -900
            draft.alertChanged = true
        }
        if !new && draft.end <= draft.start {
            draft.end = draft.start.addingTimeInterval(Double(prefs.defaultMinutes) * 60)
        }
    }

    // MARK: Typing

    private func readText() {
        guard let base else { return }
        let found = QuickParse.parse(text, defaultMinutes: prefs.defaultMinutes)
        draft.title = found.title
        if !changedWhen {
            setAllDay(found.isAllDay)
            draft.start = found.start ?? base.start
            draft.end = found.end ?? base.end
            if found.isAllDay && found.start == nil { draft.end = draft.start }
        }
        if !changedPlace { draft.location = found.location ?? "" }
        if !draft.repeatChanged { draft.repeats = found.repeats ?? .never }
    }

    // MARK: Saving

    private func startSaving() {
        guard let original, original.isRecurring else {
            save(future: false)
            return
        }
        // A new repeat schedule can only apply from here on.
        if draft.repeatChanged { save(future: true) } else { asksWhich = true }
    }

    private func save(future: Bool) {
        do {
            try store.save(draft, original: original, future: future)
            dismiss()
            onSaved()
        } catch {
            problem = error.localizedDescription
        }
    }
}
