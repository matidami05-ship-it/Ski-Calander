import SwiftUI

struct SettingsView: View {
    @Environment(CalendarStore.self) private var store
    @Environment(Prefs.self) private var prefs
    @State private var notificationsBlocked = false

    var body: some View {
        @Bindable var prefs = prefs
        NavigationStack {
            Form {
                Section {
                    Picker("Save to", selection: $prefs.defaultCalendar) {
                        Text(iPhoneChoice).tag("")
                        ForEach(store.editableCalendars) { calendar in
                            Label {
                                Text("\(calendar.name) (\(calendar.account))")
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(calendar.color)
                            }
                            .tag(calendar.id)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Picker("Length", selection: $prefs.defaultMinutes) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
                            Text(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                                .tag(minutes)
                        }
                    }
                    Picker("Alert", selection: $prefs.defaultAlert) {
                        Text("None").tag(-1)
                        ForEach([0, 300, 600, 900, 1800, 3600, 86400], id: \.self) { seconds in
                            Text(Draft.alertTitle(-seconds, allDay: false)).tag(seconds)
                        }
                    }
                } header: {
                    Text("New events")
                } footer: {
                    Text("New events are saved to this calendar. You can still pick another one while adding an event.")
                }

                Section("Look") {
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Theme.all) { swatch($0) }
                        }
                        .padding(.vertical, 6)
                    }
                    .scrollIndicators(.hidden)
                    Picker("Week starts on", selection: $prefs.weekStart) {
                        Text("Same as iPhone").tag(0)
                        Text("Sunday").tag(1)
                        Text("Monday").tag(2)
                    }
                    Toggle("Weather on each day", isOn: $prefs.showWeather)
                }

                Section {
                    Toggle("Combine duplicates", isOn: $prefs.mergeDuplicates)
                } footer: {
                    Text("Shows an event once when two calendars have the same title and time, such as a holiday in both the US and Holidays calendars.")
                }

                ForEach(accounts, id: \.self) { account in
                    Section(account) {
                        ForEach(store.calendars.filter { $0.account == account }) { calendar in
                            Toggle(isOn: isShown(calendar.id)) {
                                Label {
                                    Text(calendar.name)
                                } icon: {
                                    Image(systemName: "circle.fill").foregroundStyle(calendar.color)
                                }
                            }
                        }
                    }
                }

                Section {
                    Toggle("Event alerts", isOn: $prefs.eventAlerts)
                    if prefs.eventAlerts {
                        Button("Send a test alert") {
                            Task {
                                notificationsBlocked = !(await MorningSummary.askPermission())
                                await EventAlerts.sendTest()
                            }
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text(notificationsBlocked
                        ? "Notifications are off for Ski Calendar. Turn them on in the Settings app, under Ski Calendar."
                        : "Apple's Calendar app sends its own alerts too. To get only these, open the Settings app and turn off notifications for Calendar.")
                }

                Section {
                    Toggle("Morning summary", isOn: $prefs.morningSummary)
                    if prefs.morningSummary {
                        DatePicker("Time", selection: morningTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text(notificationsBlocked
                        ? "Notifications are off for Ski Calendar. Turn them on in the Settings app to get the summary."
                        : "A notification listing the day's events. Days with nothing planned are skipped.")
                }

                Section {
                    Link("Weather by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                } footer: {
                    Text("For the forecast, your approximate location is sent to Open-Meteo. Your events never leave your calendars.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .modifier(CloseButton())
        }
        .onChange(of: prefs.morningSummary) { _, isOn in
            guard isOn, !store.isDemo else { reschedule(); return }
            Task {
                notificationsBlocked = !(await MorningSummary.askPermission())
                reschedule()
            }
        }
        .onChange(of: prefs.morningTime) { reschedule() }
        .onChange(of: prefs.eventAlerts) { _, isOn in
            guard !store.isDemo else { return }
            Task {
                if isOn { notificationsBlocked = !(await MorningSummary.askPermission()) }
                await EventAlerts.schedule(prefs: prefs)
            }
        }
    }

    /// Names the calendar the iPhone would use, so the choice isn't a mystery.
    private var iPhoneChoice: String {
        let name = store.calendars.first { $0.id == store.systemCalendarID }?.name
        return name.map { "Same as iPhone (\($0))" } ?? "Same as iPhone"
    }

    private var accounts: [String] {
        var seen: [String] = []
        for calendar in store.calendars where !seen.contains(calendar.account) { seen.append(calendar.account) }
        return seen.sorted()
    }

    private func isShown(_ id: String) -> Binding<Bool> {
        Binding {
            !prefs.hidden.contains(id)
        } set: { shown in
            var hidden = prefs.hidden
            hidden.remove(id)
            if !shown { hidden.insert(id) }
            prefs.hidden = hidden
        }
    }

    private var morningTime: Binding<Date> {
        Binding {
            Cal.current.date(bySettingHour: prefs.morningTime / 60, minute: prefs.morningTime % 60, second: 0, of: Date()) ?? Date()
        } set: { new in
            let parts = Cal.current.dateComponents([.hour, .minute], from: new)
            prefs.morningTime = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        }
    }

    private func reschedule() {
        Task { await MorningSummary.schedule(days: store.days, prefs: prefs) }
    }

    private func swatch(_ theme: Theme) -> some View {
        Button { prefs.themeID = theme.id } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.background)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(theme.accent).frame(width: 16, height: 16).padding(8)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(prefs.themeID == theme.id ? Color.accentColor : Color.secondary.opacity(0.3),
                                    lineWidth: prefs.themeID == theme.id ? 3 : 1)
                    }
                    .frame(width: 60, height: 76)
                Text(theme.name).font(.caption).foregroundStyle(Color.primary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(prefs.themeID == theme.id ? .isSelected : [])
    }
}
