import SwiftUI
import WidgetKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var taste = Taste.shared
    @State private var picks = WeekendPicks.shared
    @State private var key = ""
    @State private var keyStatus: String?
    @State private var checking = false
    @State private var hasKey = KeyStore.hasClaudeKey
    @State private var newLike = ""
    @AppStorage("homeStation") private var homeStationID = ""

    var body: some View {
        NavigationStack {
            Form {
                keySection
                likesSection
                onTheWaySection
                weekendSection
                subwaySection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    // MARK: Claude

    private var keySection: some View {
        Section {
            if hasKey {
                LabeledContent("Claude key", value: KeyStore.borrowedFrom.map { "Using the one from \($0)" } ?? "Added")
                LabeledContent("Spent this month", value: Spend.thisMonth.formatted(.currency(code: "USD")))
                Button("Remove key", role: .destructive) {
                    KeyStore.claudeKey = nil
                    hasKey = false
                    keyStatus = "Removed"
                }
            } else {
                SecureField("Paste your Claude key", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task { await saveKey() }
                } label: {
                    HStack {
                        Text("Save and check")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || checking)
            }
            if let keyStatus {
                Text(keyStatus).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Claude")
        } footer: {
            Text("Ask and the weekend picks use your own Claude key, the same one as in Decant. A chat costs a cent or two; the Thursday search about 30 cents.")
        }
    }

    private func saveKey() async {
        checking = true
        KeyStore.claudeKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await Claude.checkKey()
            keyStatus = "Working ✓"
            key = ""
            hasKey = true
        } catch {
            keyStatus = (error as? LocalizedError)?.errorDescription ?? "Didn't work"
            if case ClaudeError.badKey = error { KeyStore.claudeKey = nil } else { hasKey = true }
        }
        checking = false
    }

    // MARK: Likes

    private var likesSection: some View {
        Section {
            ForEach(taste.likes, id: \.self) { like in
                Text(like)
            }
            .onDelete { taste.likes.remove(atOffsets: $0) }
            HStack {
                TextField("Add something you like", text: $newLike)
                    .onSubmit(addLike)
                Button("Add", action: addLike).disabled(newLike.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            TextField("Home area", text: $taste.home)
        } header: {
            Text("Things I like")
        } footer: {
            Text("Used for the weekend picks and in Ask. Swipe left to remove one.")
        }
    }

    private func addLike() {
        let like = newLike.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !like.isEmpty, !taste.likes.contains(like) else { return }
        taste.likes.append(like)
        newLike = ""
    }

    // MARK: On the way

    private var onTheWaySection: some View {
        Section {
            ForEach($taste.interests) { $interest in
                Toggle(isOn: $interest.on) {
                    Label(interest.label, systemImage: interest.symbol)
                }
            }
        } header: {
            Text("Suggest on the way")
        } footer: {
            Text("Places of these kinds near your route are suggested as quick stops.")
        }
    }

    // MARK: Weekend

    private var weekendSection: some View {
        Section {
            LabeledContent("Searches", value: "Thursdays, 7am")
            if let batch = picks.batch {
                LabeledContent("Last search", value: batch.fetched.formatted(.dateTime.weekday(.wide).day().month().hour().minute()))
            }
            Button("Search now") {
                Task { await picks.search() }
                dismiss()
                Router.shared.show(.weekend, detent: .medium)
            }
            .disabled(!hasKey || picks.isSearching)
        } header: {
            Text("Weekend picks")
        } footer: {
            Text("If your phone hasn't done the search by Thursday evening, you'll get a reminder, and it runs as soon as you open Stroll.")
        }
    }

    // MARK: Subway

    private var subwaySection: some View {
        Section {
            Picker("Home station", selection: $homeStationID) {
                Text("Nearest to me").tag("")
                ForEach(homeChoices) { station in
                    Text(station.name).tag(station.id)
                }
            }
            .onChange(of: homeStationID) { _, id in
                var snapshot = WidgetSnapshot.load()
                snapshot.homeStationID = id.isEmpty ? nil : id
                snapshot.save()
                WidgetCenter.shared.reloadAllTimelines()
            }
        } header: {
            Text("Subway")
        } footer: {
            Text("The train-times widget shows this station unless you pick another when editing the widget.")
        }
    }

    /// Stations near Ian, plus the current home one.
    private var homeChoices: [Station] {
        var list = Subway.nearest(to: LocationModel.shared.best, count: 25)
        if let home = Subway.station(id: homeStationID), !list.contains(home) { list.insert(home, at: 0) }
        return list
    }
}
