import EventKit
import SwiftUI

struct WeekendView: View {
    @State private var picks = WeekendPicks.shared
    @State private var router = Router.shared

    var body: some View {
        List {
            header
            if let batch = picks.batch, !batch.picks.isEmpty {
                ForEach(groups(batch.picks), id: \.0) { day, list in
                    Section {
                        ForEach(list) { pick in
                            PickRow(pick: pick)
                                .contentShape(Rectangle())
                                .onTapGesture { router.sheet = .pick(pick.id) }
                                .swipeActions(edge: .trailing) {
                                    Button("Not for me", systemImage: "hand.thumbsdown") {
                                        withAnimation { picks.skip(pick) }
                                    }
                                    .tint(.gray)
                                }
                                .swipeActions(edge: .leading) {
                                    Button("Like", systemImage: "hand.thumbsup") { picks.love(pick) }
                                        .tint(Theme.accent)
                                }
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        }
                    } header: {
                        Text(day).sectionHeader()
                    }
                }
                Text("Swipe right on things you like and left on ones you don't; next week's picks learn from it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            } else if !picks.isSearching {
                emptyState
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var header: some View {
        Section {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(picks.batch.map { "This weekend · \($0.weekendLabel)" } ?? "This weekend")
                        .font(.headline)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if picks.isSearching {
                    ProgressView()
                } else {
                    Button {
                        Task { await picks.search() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .disabled(!KeyStore.hasClaudeKey)
                    .accessibilityLabel("Search again")
                }
            }
            .listRowSeparator(.hidden)
            if let problem = picks.problem {
                Text(problem).font(.footnote).foregroundStyle(.red).listRowSeparator(.hidden)
            }
        }
    }

    private var subtitle: String {
        if picks.isSearching { return "Searching for things you'd like. About a minute." }
        guard let batch = picks.batch else { return "New picks every Thursday morning." }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEEE"
        return "\(batch.picks.count) picks, found \(f.string(from: batch.fetched)). New ones every Thursday."
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            if KeyStore.hasClaudeKey {
                Text("Every Thursday morning Stroll searches for talks, tastings, openings and exhibitions this weekend, picked for what you like.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Search now") { Task { await picks.search() } }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            } else {
                Text("Add your Claude key in Settings, and every Thursday Stroll will find things to do this weekend.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Open Settings") { router.sheet = .settings }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
            }
        }
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }

    /// Picks grouped by day, in weekend order.
    private func groups(_ list: [Pick]) -> [(String, [Pick])] {
        let names = ["Fri": "Friday", "Sat": "Saturday", "Sun": "Sunday"]
        var out: [(String, [Pick])] = []
        for pick in list {
            let key = String(pick.day.prefix(3)).capitalized
            let name = names[key] ?? (pick.day.isEmpty ? "All weekend" : pick.day)
            if let i = out.firstIndex(where: { $0.0 == name }) { out[i].1.append(pick) } else { out.append((name, [pick])) }
        }
        let rank = ["Friday": 0, "Saturday": 1, "Sunday": 2]
        return out.sorted { (rank[$0.0] ?? 3) < (rank[$1.0] ?? 3) }
    }
}

struct PickRow: View {
    var pick: Pick

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: pick.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.orange.opacity(0.14)))
            VStack(alignment: .leading, spacing: 3) {
                Text(pick.title).font(.body.weight(.semibold)).lineLimit(2)
                Text([pick.when, pick.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                if !pick.note.isEmpty {
                    Text(pick.note).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if !pick.price.isEmpty {
                Text(pick.price)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 70, alignment: .trailing)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.background.secondary))
    }
}

struct PickDetail: View {
    var id: String
    @State private var picks = WeekendPicks.shared
    @State private var calendarNote: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            if let pick = picks.batch?.picks.first(where: { $0.id == id }) {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(pick.category, systemImage: pick.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text(pick.title).font(.title2.bold())
                            if !pick.note.isEmpty { Text(pick.note).foregroundStyle(.secondary) }
                        }
                        .padding(.vertical, 4)
                    }
                    Section {
                        LabeledContent("When", value: pick.when)
                        LabeledContent("Where", value: pick.venue)
                        if !pick.address.isEmpty { LabeledContent("Address", value: pick.address) }
                        if !pick.price.isEmpty { LabeledContent("Price", value: pick.price) }
                    }
                    Section {
                        if let c = pick.coordinate {
                            Button {
                                Planner.shared.add(Place(name: pick.venue.isEmpty ? pick.title : pick.venue,
                                                         address: pick.address, category: pick.category, coordinate: c))
                                Router.shared.show(.walk, detent: .medium)
                                dismiss()
                            } label: {
                                Label("Add to my walk", systemImage: "figure.walk")
                            }
                        }
                        Button {
                            Task { calendarNote = await addToCalendar(pick) }
                        } label: {
                            Label("Add to calendar", systemImage: "calendar.badge.plus")
                        }
                        if let url = URL(string: pick.link), !pick.link.isEmpty {
                            Button { openURL(url) } label: { Label("Open the event page", systemImage: "safari") }
                        }
                    } footer: {
                        if let calendarNote { Text(calendarNote) }
                    }
                    Section {
                        Button {
                            picks.love(pick)
                            dismiss()
                        } label: { Label("More like this", systemImage: "hand.thumbsup") }
                        Button(role: .destructive) {
                            picks.skip(pick)
                            dismiss()
                        } label: { Label("Not for me", systemImage: "hand.thumbsdown") }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            } else {
                Text("This pick has gone.").foregroundStyle(.secondary)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func addToCalendar(_ pick: Pick) async -> String {
        let store = EKEventStore()
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else {
            return "Stroll needs permission to add to your calendar (Settings > Apps > Stroll > Calendars)."
        }
        let event = EKEvent(eventStore: store)
        event.title = pick.title
        event.location = [pick.venue, pick.address].filter { !$0.isEmpty }.joined(separator: ", ")
        event.notes = [pick.note, pick.link].filter { !$0.isEmpty }.joined(separator: "\n")
        if let url = URL(string: pick.link), !pick.link.isEmpty { event.url = url }
        let start = pick.startDate ?? WeekendPicks.weekend(for: .now).friday
        event.startDate = start
        event.endDate = pick.endDate ?? start.addingTimeInterval(2 * 3600)
        event.isAllDay = pick.start.count <= 10
        event.calendar = store.defaultCalendarForNewEvents
        do {
            try store.save(event, span: .thisEvent)
            return "Added to your calendar."
        } catch {
            return "Couldn't add it: \(error.localizedDescription)"
        }
    }
}
