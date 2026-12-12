import AppIntents
import SwiftUI
import WidgetKit

@main
struct StrollWidgets: WidgetBundle {
    var body: some Widget {
        TrainsWidget()
        WeekendWidget()
    }
}

// MARK: - Train times

struct TrainsEntry: TimelineEntry {
    let date: Date
    let board: StationBoard?
    let station: Station?
}

struct TrainsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TrainsEntry {
        TrainsEntry(date: .now, board: Sample.board, station: Subway.defaultStation)
    }

    func snapshot(for configuration: TrainsWidgetIntent, in context: Context) async -> TrainsEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entry(for: configuration)
    }

    func timeline(for configuration: TrainsWidgetIntent, in context: Context) async -> Timeline<TrainsEntry> {
        let first = await entry(for: configuration)
        // One entry a minute so the countdowns tick down, then fetch again.
        let entries = (0..<10).map { i in
            TrainsEntry(date: first.date.addingTimeInterval(Double(i) * 60), board: first.board, station: first.station)
        }
        return Timeline(entries: entries, policy: .after(first.date.addingTimeInterval(5 * 60)))
    }

    private func entry(for configuration: TrainsWidgetIntent) async -> TrainsEntry {
        let snapshot = WidgetSnapshot.load()
        let id = configuration.station?.id ?? snapshot.homeStationID ?? snapshot.nearestStationID
        let station = id.flatMap(Subway.station(id:)) ?? Subway.defaultStation
        guard let station else { return TrainsEntry(date: .now, board: nil, station: nil) }
        let board = try? await TrainTimes.shared.board(for: station)
        return TrainsEntry(date: .now, board: board, station: station)
    }
}

struct TrainsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "StrollTrains", intent: TrainsWidgetIntent.self, provider: TrainsProvider()) { entry in
            TrainsView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "stroll://station/\(entry.station?.id ?? "")"))
        }
        .configurationDisplayName("Train Times")
        .description("Live subway times at your station.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct TrainsView: View {
    var entry: TrainsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(inline)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.station?.name ?? "Trains").font(.headline).widgetAccentable().lineLimit(1)
                ForEach(directions.prefix(2)) { d in
                    Text("\(short(d.label)) \(times(d, count: 3))").font(.caption).lineLimit(1)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                Text(entry.station?.name ?? "Trains")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if entry.board == nil {
                    Text("No live times right now").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(directions.prefix(2)) { d in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(short(d.label))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                ForEach(upcoming(d).prefix(family == .systemSmall ? 2 : 4)) { a in
                                    HStack(spacing: 3) {
                                        RouteBullet(route: a.route, size: 16)
                                        Text(minutes(a))
                                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var directions: [StationBoard.Direction] {
        (entry.board?.directions ?? []).filter { !upcoming($0).isEmpty }
    }

    private func upcoming(_ d: StationBoard.Direction) -> [Arrival] {
        d.arrivals.filter { $0.time > entry.date.addingTimeInterval(-20) }
    }

    private func minutes(_ a: Arrival) -> String {
        let m = a.minutes(from: entry.date)
        return m == 0 ? "Now" : "\(m)m"
    }

    private func times(_ d: StationBoard.Direction, count: Int) -> String {
        upcoming(d).prefix(count).map { "\(Subway.display($0.route)) \(minutes($0))" }.joined(separator: ", ")
    }

    /// "Downtown & Brooklyn" → "Downtown".
    private func short(_ label: String) -> String {
        label.components(separatedBy: " & ").first ?? label
    }

    private var inline: String {
        guard let d = directions.first else { return entry.station?.name ?? "Trains" }
        return "\(short(d.label)) \(times(d, count: 2))"
    }
}

// MARK: - Weekend

struct WeekendEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct WeekendProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekendEntry { WeekendEntry(date: .now, snapshot: Sample.weekend) }

    func getSnapshot(in context: Context, completion: @escaping (WeekendEntry) -> Void) {
        let s = WidgetSnapshot.load()
        completion(WeekendEntry(date: .now, snapshot: s.picks.isEmpty && context.isPreview ? Sample.weekend : s))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekendEntry>) -> Void) {
        completion(Timeline(entries: [WeekendEntry(date: .now, snapshot: WidgetSnapshot.load())],
                            policy: .after(.now.addingTimeInterval(6 * 3600))))
    }
}

struct WeekendWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StrollWeekend", provider: WeekendProvider()) { entry in
            WeekendWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "stroll://weekend"))
        }
        .configurationDisplayName("This Weekend")
        .description("Things to do this weekend, picked for you.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct WeekendWidgetView: View {
    var entry: WeekendEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("This weekend").font(.subheadline.weight(.bold))
                Spacer()
                Text(entry.snapshot.weekendLabel).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if entry.snapshot.picks.isEmpty {
                Text("New picks arrive on Thursday.").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(entry.snapshot.picks.prefix(family == .systemLarge ? 6 : 3)) { pick in
                    HStack(spacing: 8) {
                        Image(systemName: pick.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.orange)
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6).fill(.orange.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(pick.title).font(.caption.weight(.semibold)).lineLimit(1)
                            Text("\(pick.when) · \(pick.venue)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Samples for the widget gallery

enum Sample {
    static var board: StationBoard {
        let now = Date()
        func a(_ r: String, _ d: String, _ m: Double) -> Arrival { Arrival(route: r, stop: "629" + d, direction: d, time: now.addingTimeInterval(m * 60)) }
        return StationBoard(stationID: "x", stationName: "68 St-Hunter College", routes: ["6"], directions: [
            .init(label: "Uptown & The Bronx", arrivals: [a("6", "N", 2), a("6", "N", 7), a("6", "N", 13), a("6", "N", 19)]),
            .init(label: "Downtown & Brooklyn", arrivals: [a("6", "S", 4), a("6", "S", 9), a("6", "S", 15), a("6", "S", 21)])
        ], fetched: now)
    }

    static var weekend: WidgetSnapshot {
        var s = WidgetSnapshot()
        s.weekendLabel = "6–8 Nov"
        s.picks = [
            .init(id: "1", title: "Burgundy tasting", when: "Fri 6pm", venue: "Wine shop", symbol: "wineglass.fill"),
            .init(id: "2", title: "Talk on AI and markets", when: "Sat 2pm", venue: "92NY", symbol: "mic.fill"),
            .init(id: "3", title: "New exhibition", when: "Sun", venue: "The Met", symbol: "photo.artframe")
        ]
        return s
    }
}
