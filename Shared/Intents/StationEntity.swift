import AppIntents
import Foundation
import WidgetKit

/// A subway station, for Siri, Shortcuts and the train-times widget.
struct StationEntity: AppEntity, Identifiable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Station"
    static let defaultQuery = StationQuery()

    var id: String
    var name: String
    var routes: [String]

    init(_ station: Station) {
        id = station.id
        name = station.name
        routes = station.routes
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(routes.map(Subway.display).joined(separator: " "))")
    }
}

struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        identifiers.compactMap(Subway.station(id:)).map(StationEntity.init)
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        let words = Subway.normalise(string).split(separator: " ")
        return Subway.stations
            .filter { s in
                let name = Subway.normalise(s.name + " " + s.routes.joined(separator: " "))
                return words.allSatisfy { name.contains($0) }
            }
            .prefix(30)
            .map(StationEntity.init)
    }

    func suggestedEntities() async throws -> [StationEntity] {
        let snapshot = WidgetSnapshot.load()
        var list: [Station] = []
        for id in [snapshot.homeStationID, snapshot.nearestStationID].compactMap({ $0 }) {
            if let s = Subway.station(id: id), !list.contains(s) { list.append(s) }
        }
        if let centre = list.first?.coordinate ?? Subway.defaultStation?.coordinate {
            for s in Subway.nearest(to: centre, count: 20) where !list.contains(s) { list.append(s) }
        }
        return list.map(StationEntity.init)
    }

    func defaultResult() async -> StationEntity? {
        let snapshot = WidgetSnapshot.load()
        let id = snapshot.homeStationID ?? snapshot.nearestStationID
        return (id.flatMap(Subway.station(id:)) ?? Subway.defaultStation).map(StationEntity.init)
    }
}

/// What the train-times widget is set to.
struct TrainsWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Train Times"
    static let description = IntentDescription("Live subway times at a station.")

    @Parameter(title: "Station")
    var station: StationEntity?

    init() {}
}

extension Subway {
    /// 68 St–Hunter College, near Ian's flat, until the app knows better.
    static var defaultStation: Station? {
        stations.first { $0.name.hasPrefix("68 St") && $0.routes.contains("6") } ?? stations.first
    }
}
