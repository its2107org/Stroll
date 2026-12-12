import SwiftUI
import WidgetKit

struct SubwayView: View {
    @State private var router = Router.shared
    @State private var location = LocationModel.shared
    @State private var boards: [String: StationBoard] = [:]
    @State private var failed: Set<String> = []
    @State private var query = ""
    @State private var tick = Date()
    @AppStorage("homeStation") private var homeStationID = ""
    @FocusState private var searching: Bool

    var body: some View {
        List {
            Section {
                SearchField(text: $query, prompt: "Find a station", focused: $searching)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
            }
            if !query.isEmpty {
                ForEach(matches) { station in
                    Button {
                        query = ""
                        searching = false
                        router.selectedStationID = station.id
                        router.detent = .medium
                        router.fly(to: station.coordinate)
                    } label: {
                        StationTitle(station: station, walk: walkMinutes(to: station))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                ForEach(shown) { station in
                    StationCard(station: station, board: boards[station.id], failed: failed.contains(station.id),
                                walk: walkMinutes(to: station), isHome: homeStationID == station.id, now: tick) {
                        setHome(station)
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        router.selectedStationID = station.id
                        router.fly(to: station.coordinate)
                    }
                }
                Text("Live times from the MTA. Pull down to refresh.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .refreshable { await load() }
        .onChange(of: searching) { _, on in if on { router.detent = .large } }
        .task(id: shown.map(\.id)) {
            // Keeps the times fresh while this screen is open.
            while !Task.isCancelled {
                await load()
                for _ in 0..<6 {
                    try? await Task.sleep(for: .seconds(5))
                    tick = .now
                }
            }
        }
    }

    /// The chosen station (if any), then the closest few, then home.
    private var shown: [Station] {
        var list: [Station] = []
        if let id = router.selectedStationID, let s = Subway.station(id: id) { list.append(s) }
        for s in Subway.nearest(to: location.best, count: 4) where !list.contains(s) { list.append(s) }
        if !homeStationID.isEmpty, let home = Subway.station(id: homeStationID), !list.contains(home) { list.append(home) }
        return Array(list.prefix(5))
    }

    private var matches: [Station] {
        let words = Subway.normalise(query).split(separator: " ")
        guard !words.isEmpty else { return [] }
        return Subway.stations
            .filter { s in
                let name = Subway.normalise(s.name + " " + s.routes.joined(separator: " "))
                return words.allSatisfy { name.contains($0) }
            }
            .sorted { $0.distance(to: location.best) < $1.distance(to: location.best) }
            .prefix(20).map { $0 }
    }

    private func walkMinutes(to station: Station) -> Int {
        max(1, Int(RouteSolver.gridMinutes(location.best, station.coordinate).rounded()))
    }

    private func load() async {
        for station in shown {
            if let board = try? await TrainTimes.shared.board(for: station) {
                boards[station.id] = board
                failed.remove(station.id)
            } else {
                failed.insert(station.id)
            }
        }
        tick = .now
    }

    private func setHome(_ station: Station) {
        homeStationID = homeStationID == station.id ? "" : station.id
        var snapshot = WidgetSnapshot.load()
        snapshot.homeStationID = homeStationID.isEmpty ? nil : homeStationID
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct StationTitle: View {
    var station: Station
    var walk: Int

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(station.name).font(.headline).lineLimit(1)
                HStack(spacing: 3) {
                    ForEach(station.routes, id: \.self) { RouteBullet(route: $0, size: 20) }
                }
            }
            Spacer(minLength: 0)
            Label("\(walk) min", systemImage: "figure.walk")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

struct StationCard: View {
    var station: Station
    var board: StationBoard?
    var failed: Bool
    var walk: Int
    var isHome: Bool
    var now: Date
    var toggleHome: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                StationTitle(station: station, walk: walk)
                Menu {
                    Button(isHome ? "Stop using as home station" : "Use as home station (for widgets)",
                           systemImage: isHome ? "house.slash" : "house") { toggleHome() }
                } label: {
                    Image(systemName: isHome ? "house.fill" : "ellipsis")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(isHome ? Theme.accent : .secondary)
            }
            if let board {
                if board.isEmpty {
                    Text("No trains showing right now.").font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(board.directions.filter { !$0.arrivals.isEmpty }) { direction in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(direction.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(direction.arrivals.filter { $0.time > now.addingTimeInterval(-30) }.prefix(5)) { a in
                                    ArrivalChip(arrival: a, now: now)
                                }
                            }
                        }
                    }
                }
            } else if failed {
                Label("Couldn't reach the MTA. Pull down to try again.", systemImage: "wifi.exclamationmark")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.background.secondary))
    }
}

struct ArrivalChip: View {
    var arrival: Arrival
    var now: Date

    var body: some View {
        let m = arrival.minutes(from: now)
        HStack(spacing: 6) {
            RouteBullet(route: arrival.route, size: 20)
            Text(m == 0 ? "Now" : "\(m) min")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.leading, 4)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
    }
}
