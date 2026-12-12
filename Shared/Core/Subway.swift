import CoreLocation
import Foundation
import SwiftUI

// MARK: - Stations

/// One subway station you can walk into (a "complex" may join several lines' platforms).
struct Station: Codable, Identifiable, Hashable, Sendable {
    struct Platform: Codable, Hashable, Sendable {
        var stop: String
        var routes: [String]
        var north: String
        var south: String
        var lat: Double
        var lon: Double
    }

    var id: String
    var name: String
    var borough: String
    var lat: Double
    var lon: Double
    var platforms: [Platform]

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }

    /// Every line that stops here, in the MTA's usual order.
    var routes: [String] {
        var seen = Set<String>()
        return platforms.flatMap(\.routes).filter { seen.insert($0).inserted }.sorted(by: Subway.routeOrder)
    }

    func distance(to coordinate: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: lat, longitude: lon).distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }
}

enum Subway {
    static let stations: [Station] = {
        let bundle = Bundle(for: BundleMarker.self)
        guard let url = bundle.url(forResource: "stations", withExtension: "json") ?? Bundle.main.url(forResource: "stations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([Station].self, from: data) else { return [] }
        return list
    }()

    static func station(id: String) -> Station? { stations.first { $0.id == id } }

    static func nearest(to coordinate: CLLocationCoordinate2D, count: Int = 1) -> [Station] {
        stations
            .map { ($0, $0.distance(to: coordinate)) }
            .sorted { $0.1 < $1.1 }
            .prefix(count)
            .map(\.0)
    }

    /// Finds a station by what someone typed or said ("68th", "Lex 59", "Grand Central").
    static func find(_ text: String) -> Station? {
        let wanted = normalise(text)
        guard !wanted.isEmpty else { return nil }
        if let exact = stations.first(where: { normalise($0.name) == wanted }) { return exact }
        let words = wanted.split(separator: " ")
        let scored = stations.map { station -> (Station, Int) in
            let name = normalise(station.name)
            return (station, words.filter { name.contains($0) }.count)
        }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 > 0 else { return nil }
        return best.0
    }

    static func normalise(_ text: String) -> String {
        var s = text.lowercased()
        for (a, b) in [("street", "st"), ("avenue", "av"), ("ave", "av"), ("–", "-"), ("—", "-"), ("/", " "), ("-", " "), ("station", "")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        s = s.replacingOccurrences(of: "(\\d+)(st|nd|rd|th)\\b", with: "$1", options: .regularExpression)
        return s.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: Lines

    static let order = ["1", "2", "3", "4", "5", "6", "6X", "7", "7X", "A", "C", "E", "B", "D", "F", "FX", "M", "G", "J", "Z", "L", "N", "Q", "R", "W", "S", "GS", "FS", "H", "SI", "SIR"]

    static func routeOrder(_ a: String, _ b: String) -> Bool {
        (order.firstIndex(of: a) ?? 99, a) < (order.firstIndex(of: b) ?? 99, b)
    }

    /// The MTA's own line colours.
    static func colour(for route: String) -> Color {
        switch route {
        case "1", "2", "3": Color(red: 0.933, green: 0.208, blue: 0.180)
        case "4", "5", "6", "6X": Color(red: 0, green: 0.576, blue: 0.235)
        case "7", "7X": Color(red: 0.725, green: 0.200, blue: 0.678)
        case "A", "C", "E": Color(red: 0, green: 0.224, blue: 0.651)
        case "B", "D", "F", "FX", "M": Color(red: 1, green: 0.388, blue: 0.098)
        case "G": Color(red: 0.424, green: 0.745, blue: 0.271)
        case "J", "Z": Color(red: 0.600, green: 0.400, blue: 0.200)
        case "L": Color(red: 0.655, green: 0.663, blue: 0.675)
        case "N", "Q", "R", "W": Color(red: 0.988, green: 0.800, blue: 0.039)
        case "SI", "SIR": Color(red: 0, green: 0.224, blue: 0.651)
        default: Color(red: 0.502, green: 0.506, blue: 0.514)
        }
    }

    static func textColour(for route: String) -> Color {
        ["N", "Q", "R", "W"].contains(route) ? .black : .white
    }

    /// What's printed on the bullet.
    static func display(_ route: String) -> String {
        switch route {
        case "GS", "FS", "H": "S"
        case "6X": "6"
        case "7X": "7"
        case "FX": "F"
        case "SI", "SIR": "SIR"
        default: route
        }
    }

    // MARK: Live feeds

    static let feedBase = "https://api-endpoint.mta.info/Dataservice/mtagtfsfeeds/nyct%2Fgtfs"

    /// Which live feeds carry each line.
    static func feeds(for routes: [String]) -> [String] {
        var out: [String] = []
        func add(_ f: String) { if !out.contains(f) { out.append(f) } }
        for route in routes {
            switch route {
            case "1", "2", "3", "4", "5", "6", "6X", "7", "7X", "GS": add("")
            case "A", "C", "E", "H": add("-ace")
            case "B", "D", "F", "FX", "M", "FS": add("-bdfm")
            case "G": add("-g")
            case "J", "Z": add("-jz")
            case "N", "Q", "R", "W": add("-nqrw")
            case "L": add("-l")
            case "SI", "SIR": add("-si")
            case "S": add(""); add("-ace"); add("-bdfm")
            default: add("")
            }
        }
        return out
    }
}

/// Only here so `Bundle(for:)` finds the right bundle in the app and in the widget.
private final class BundleMarker {}

// MARK: - Arrivals

struct Arrival: Codable, Hashable, Identifiable, Sendable {
    var route: String
    var stop: String
    /// "N" or "S".
    var direction: String
    var time: Date

    var id: String { "\(route)-\(stop)-\(time.timeIntervalSince1970)" }

    func minutes(from now: Date = .now) -> Int { max(0, Int((time.timeIntervalSince(now) / 60).rounded(.down))) }
}

/// The next trains at a station, grouped by which way they're going.
struct StationBoard: Codable, Hashable, Sendable {
    struct Direction: Codable, Hashable, Identifiable, Sendable {
        var label: String
        var arrivals: [Arrival]
        var id: String { label }
    }

    var stationID: String
    var stationName: String
    var routes: [String]
    var directions: [Direction]
    var fetched: Date

    var isEmpty: Bool { directions.allSatisfy { $0.arrivals.isEmpty } }

    /// One plain line per direction, for Siri and the chat.
    var spoken: String {
        guard !isEmpty else { return "No trains are showing at \(stationName) right now." }
        let now = Date()
        return directions.filter { !$0.arrivals.isEmpty }.map { d in
            let times = d.arrivals.prefix(3).map { a in
                let m = a.minutes(from: now)
                return "\(Subway.display(a.route)) \(m == 0 ? "now" : "in \(m) min")"
            }
            return "\(d.label): " + times.joined(separator: ", ")
        }.joined(separator: ". ")
    }
}

actor TrainTimes {
    static let shared = TrainTimes()

    private var cache: [String: (Date, [Arrival])] = [:]
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    func board(for station: Station, now: Date = .now) async throws -> StationBoard {
        let stops = Set(station.platforms.flatMap { [$0.stop + "N", $0.stop + "S"] })
        var arrivals: [Arrival] = []
        var lastError: Error?
        var anyWorked = false
        for feed in Subway.feeds(for: station.platforms.flatMap(\.routes)) {
            do {
                arrivals += try await self.arrivals(feed: feed, now: now).filter { stops.contains($0.stop) }
                anyWorked = true
            } catch {
                lastError = error
            }
        }
        if !anyWorked, let lastError { throw lastError }

        var directions: [StationBoard.Direction] = []
        var seenLabels: [String: Int] = [:]
        for platform in station.platforms {
            for (suffix, label) in [("N", platform.north), ("S", platform.south)] {
                let name = label.isEmpty ? (suffix == "N" ? "Uptown" : "Downtown") : label
                let list = arrivals.filter { $0.stop == platform.stop + suffix }
                if let i = seenLabels[name] {
                    directions[i].arrivals += list
                } else {
                    seenLabels[name] = directions.count
                    directions.append(.init(label: name, arrivals: list))
                }
            }
        }
        for i in directions.indices {
            var seen = Set<String>()
            directions[i].arrivals = directions[i].arrivals
                .filter { $0.time > now.addingTimeInterval(-30) && $0.time < now.addingTimeInterval(90 * 60) }
                .sorted { $0.time < $1.time }
                .filter { seen.insert("\($0.route)-\(Int($0.time.timeIntervalSince1970 / 20))").inserted }
                .prefix(6).map { $0 }
        }
        return StationBoard(stationID: station.id, stationName: station.name, routes: station.routes,
                            directions: directions, fetched: now)
    }

    private func arrivals(feed: String, now: Date) async throws -> [Arrival] {
        if let (when, list) = cache[feed], now.timeIntervalSince(when) < 20 { return list }
        guard let url = URL(string: Subway.feedBase + feed) else { return [] }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let list = GTFSRealtime.arrivals(in: data)
        cache[feed] = (now, list)
        return list
    }
}

// MARK: - Reading the MTA's live feed

/// Reads just the parts of a GTFS-realtime message we need (which train, which stop, what time),
/// without a full protocol-buffer library.
enum GTFSRealtime {
    static func arrivals(in data: Data) -> [Arrival] {
        let bytes = [UInt8](data)
        var out: [Arrival] = []
        var reader = ProtoReader(bytes: bytes, range: 0..<bytes.count)
        while let (field, wire) = reader.nextKey() {
            if field == 2, wire == 2, let entity = reader.message() {
                out += arrivals(entity: entity, bytes: bytes)
            } else {
                reader.skip(wire)
            }
        }
        return out
    }

    private static func arrivals(entity range: Range<Int>, bytes: [UInt8]) -> [Arrival] {
        var reader = ProtoReader(bytes: bytes, range: range)
        while let (field, wire) = reader.nextKey() {
            if field == 3, wire == 2, let update = reader.message() {
                return arrivals(tripUpdate: update, bytes: bytes)
            }
            reader.skip(wire)
        }
        return []
    }

    private static func arrivals(tripUpdate range: Range<Int>, bytes: [UInt8]) -> [Arrival] {
        var reader = ProtoReader(bytes: bytes, range: range)
        var route = ""
        var updates: [(String, Int64)] = []
        while let (field, wire) = reader.nextKey() {
            if field == 1, wire == 2, let trip = reader.message() {
                var t = ProtoReader(bytes: bytes, range: trip)
                while let (f, w) = t.nextKey() {
                    if f == 5, w == 2, let r = t.string() { route = r } else { t.skip(w) }
                }
            } else if field == 2, wire == 2, let stu = reader.message() {
                var s = ProtoReader(bytes: bytes, range: stu)
                var stop = ""
                var arrival: Int64 = 0
                var departure: Int64 = 0
                while let (f, w) = s.nextKey() {
                    if f == 4, w == 2, let id = s.string() {
                        stop = id
                    } else if f == 2 || f == 3, w == 2, let event = s.message() {
                        var e = ProtoReader(bytes: bytes, range: event)
                        while let (ef, ew) = e.nextKey() {
                            if ef == 2, ew == 0, let v = e.varint() {
                                if f == 2 { arrival = Int64(bitPattern: v) } else { departure = Int64(bitPattern: v) }
                            } else {
                                e.skip(ew)
                            }
                        }
                    } else {
                        s.skip(w)
                    }
                }
                let time = arrival > 0 ? arrival : departure
                if !stop.isEmpty, time > 0 { updates.append((stop, time)) }
            } else {
                reader.skip(wire)
            }
        }
        guard !route.isEmpty else { return [] }
        return updates.map { stop, time in
            Arrival(route: route, stop: stop, direction: String(stop.suffix(1)), time: Date(timeIntervalSince1970: TimeInterval(time)))
        }
    }
}

struct ProtoReader {
    let bytes: [UInt8]
    var index: Int
    let end: Int

    init(bytes: [UInt8], range: Range<Int>) {
        self.bytes = bytes
        index = range.lowerBound
        end = min(range.upperBound, bytes.count)
    }

    mutating func varint() -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while index < end, shift < 64 {
            let b = bytes[index]
            index += 1
            result |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 { return result }
            shift += 7
        }
        return nil
    }

    mutating func nextKey() -> (Int, Int)? {
        guard index < end, let key = varint() else { return nil }
        return (Int(key >> 3), Int(key & 7))
    }

    /// The byte range of an embedded message (or string), moving past it.
    mutating func message() -> Range<Int>? {
        guard let length = varint() else { return nil }
        let start = index
        guard length <= UInt64(max(0, end - start)) else { index = end; return nil }
        let stop = start + Int(length)
        index = stop
        return start..<stop
    }

    mutating func string() -> String? {
        guard let range = message() else { return nil }
        return String(decoding: bytes[range], as: UTF8.self)
    }

    mutating func skip(_ wire: Int) {
        switch wire {
        case 0: _ = varint()
        case 1: index = min(end, index + 8)
        case 2: _ = message()
        case 5: index = min(end, index + 4)
        default: index = end
        }
    }
}

// MARK: - A line bullet

struct RouteBullet: View {
    var route: String
    var size: CGFloat = 22

    var body: some View {
        let label = Subway.display(route)
        Text(label)
            .font(.system(size: size * (label.count > 1 ? 0.42 : 0.6), weight: .bold, design: .rounded))
            .foregroundStyle(Subway.textColour(for: route))
            .frame(width: size, height: size)
            .background(Circle().fill(Subway.colour(for: route)))
            .accessibilityLabel("\(label) train")
    }
}
