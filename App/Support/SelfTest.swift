import CoreLocation
import Foundation
import MapKit

/// Checks run on the build machine (started with -StrollSelfTest): station data, the live MTA
/// feed, route ordering, Maps walking routes, finds along the way and the weekend dates.
@MainActor
enum SelfTest {
    nonisolated static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-StrollSelfTest") }

    static func runIfRequested() async -> Bool {
        guard isRequested else { return false }
        var results: [[String: Any]] = []
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            results.append(["check": name, "ok": ok, "detail": detail])
        }

        // 1. Stations.
        let stations = Subway.stations
        check("station list loads", stations.count > 400, "\(stations.count)")
        let home = Subway.defaultStation
        check("68 St-Hunter College found, 6 train", home?.name.hasPrefix("68 St") == true && home?.routes.contains("6") == true,
              home.map { "\($0.name) \($0.routes)" } ?? "nil")
        let lex59 = Subway.stations.first { Set($0.routes).isSuperset(of: ["4", "5", "6", "N", "R", "W"]) }
        check("Lexington Av/59 St joins the 4 5 6 and N R W", lex59 != nil, lex59.map { "\($0.name) \($0.routes)" } ?? "nil")
        let found59 = Subway.find("Lexington Av 59 St")
        check("finds a station by name", found59?.name.contains("59") == true, found59?.name ?? "nil")
        let near = Subway.nearest(to: LocationModel.fallback).first
        check("nearest station to Lenox Hill is close", (near?.distance(to: LocationModel.fallback) ?? 9999) < 700, near?.name ?? "nil")
        check("feed chosen for each line", Subway.feeds(for: ["6"]) == [""] && Subway.feeds(for: ["Q"]) == ["-nqrw"]
              && Subway.feeds(for: ["F", "A"]) == ["-bdfm", "-ace"])

        // 2. Reading the live feed format.
        let sample = Self.sampleFeed(route: "6", stop: "629N", time: 1_800_000_000)
        let parsed = GTFSRealtime.arrivals(in: sample)
        check("reads a made-up train feed", parsed.count == 1 && parsed.first?.route == "6" && parsed.first?.stop == "629N"
              && parsed.first?.time == Date(timeIntervalSince1970: 1_800_000_000), "\(parsed)")
        if let url = URL(string: Subway.feedBase), let (data, _) = try? await URLSession.shared.data(from: url) {
            let live = GTFSRealtime.arrivals(in: data)
            check("reads the MTA's live 1-7 feed", live.filter { $0.time > .now }.count > 50, "\(live.count) arrivals, \(data.count) bytes")
        } else {
            check("reads the MTA's live 1-7 feed", false, "no answer from the MTA")
        }
        if let home, let board = try? await TrainTimes.shared.board(for: home) {
            let count = board.directions.reduce(0) { $0 + $1.arrivals.count }
            check("live board at 68 St has both directions", board.directions.count >= 2 && count > 0, board.spoken)
        } else {
            check("live board at 68 St has both directions", false, "failed")
        }
        if let lex59, let board = try? await TrainTimes.shared.board(for: lex59) {
            let lines = Set(board.directions.flatMap(\.arrivals).map(\.route))
            check("Lexington Av/59 St board joins several lines", lines.count >= 2, "\(lines.sorted())")
        } else {
            check("Lexington Av/59 St board joins several lines", false, "failed")
        }

        // 3. Best order.
        var generator = SeededRandom(seed: 7)
        var allExact = true
        for trial in 0..<20 {
            let n = 3 + trial % 5
            let points = (0...n).map { _ in (Double.random(in: 0...10, using: &generator), Double.random(in: 0...10, using: &generator)) }
            let cost = points.map { a in points.map { b in hypot(a.0 - b.0, a.1 - b.1) * Double.random(in: 1...1.3, using: &generator) } }
            for back in [false, true] {
                let order = RouteSolver.bestOrder(cost: cost, returnToStart: back)
                let best = Self.bruteForce(cost: cost, returnToStart: back)
                if abs(RouteSolver.totalCost(order, cost: cost, returnToStart: back) - best) > 1e-6 || Set(order) != Set(1...n) {
                    allExact = false
                }
            }
        }
        check("best order matches trying every order", allExact)
        let big = (0...15).map { i in (0...15).map { j in Double(abs(i - j)) } }
        let bigOrder = RouteSolver.bestOrder(cost: big, returnToStart: false)
        check("15 stops in a line are visited in order", bigOrder == Array(1...15), "\(bigOrder)")
        let lex68 = CLLocationCoordinate2D(latitude: 40.76814, longitude: -73.96446)
        let lex88 = CLLocationCoordinate2D(latitude: 40.78070, longitude: -73.95530)
        let along = RouteSolver.gridMetres(lex68, lex88)
        check("20 blocks up Lexington is about a mile", along > 1450 && along < 1750, "\(Int(along)) m")

        // 4. Maps: a real walking route, and a whole walk.
        let leg = await Planner.walkingLeg(from: Place(name: "68 St", coordinate: lex68), to: Place(name: "88 St", coordinate: lex88))
        check("Maps gives a walking route", !leg.estimated && leg.minutes > 12 && leg.minutes < 30,
              "\(Int(leg.minutes)) min, \(Int(leg.metres)) m, estimated \(leg.estimated)")
        let planner = Planner.shared
        planner.clear()
        planner.start = Place(name: "Home", coordinate: LocationModel.fallback)
        // Added out of order on purpose: the best walk goes 72nd, 79th, 86th.
        planner.add(Place(name: "86th & Madison", coordinate: .init(latitude: 40.78069, longitude: -73.95997)), replan: false)
        planner.add(Place(name: "72nd & Madison", coordinate: .init(latitude: 40.77193, longitude: -73.96637)), replan: false)
        planner.add(Place(name: "79th & Madison", coordinate: .init(latitude: 40.77630, longitude: -73.96316)), replan: false)
        let plan = await planner.planNow()
        check("walk planned in the sensible order", plan?.order.map(\.name) == ["72nd & Madison", "79th & Madison", "86th & Madison"],
              plan?.order.map(\.name).joined(separator: ", ") ?? "nil")
        check("walk has a Maps route for each leg", plan?.legs.count == 3 && plan?.legs.allSatisfy { !$0.estimated } == true,
              plan?.summary ?? "nil")
        await planner.findSuggestions()
        check("finds places on the way", !planner.suggestions.isEmpty,
              planner.suggestions.prefix(6).map { "\($0.place.name) (\($0.kind.label), +\(Int($0.detour)))" }.joined(separator: "; "))
        if let first = planner.suggestions.first, let lines = plan?.legs.compactMap(\.polyline) {
            let off = AlongTheWay.distance(from: first.place.coordinate, to: lines)
            check("suggestions are near the route", off <= AlongTheWay.reach, "\(Int(off)) m")
        }
        planner.returnToStart = true
        let loop = await planner.planNow()
        check("round trip ends at the start", loop?.legs.count == 4 && loop?.legs.last?.to.name == "Home", loop?.summary ?? "nil")
        planner.clear()

        // 5. Map search.
        let shops = await Chat.search("bookstore", around: LocationModel.fallback, span: 0.03)
        check("map search finds bookshops nearby", !shops.isEmpty, shops.prefix(3).map(\.name).joined(separator: ", "))

        // 6. Weekend dates and answers.
        let ny = WeekendPicks.newYork
        let saturday = ny.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 12))!
        let thursday = WeekendPicks.thursday(for: saturday)
        check("Saturday belongs to that Thursday", ny.component(.day, from: thursday) == 5, "\(thursday)")
        check("weekend label", WeekendPicks.weekend(for: saturday).label == "6–8 Nov", WeekendPicks.weekend(for: saturday).label)
        let wednesday = ny.date(from: DateComponents(year: 2026, month: 11, day: 4, hour: 12))!
        let next = WeekendPicks.nextSearchTime(after: wednesday)
        check("next search Thursday 7am", ny.component(.day, from: next) == 5 && ny.component(.hour, from: next) == 7, "\(next)")
        let monthEnd = ny.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 9))!
        check("weekend across months", WeekendPicks.weekend(for: monthEnd).label == "30 Oct–1 Nov", WeekendPicks.weekend(for: monthEnd).label)
        let answer = """
        I found these.
        {"picks":[{"title":"Burgundy tasting","when":"Sat 7 Nov, 2–5pm","day":"Sat","venue":"Shop","address":"1 Main St","category":"Wine","price":"Free","link":"https://example.com","note":"Five reds.","start":"2026-11-07T14:00","end":""},{"title":"Talk","when":"Sun","venue":"92NY","category":"Talk","price":12}]}
        """
        let decoded = Claude.lastJSONObject(in: answer).flatMap { try? JSONDecoder().decode(WeekendPicks.Answer.self, from: $0) }
        check("weekend answer read, even with odd fields", decoded?.picks.count == 2 && decoded?.picks.first?.startDate != nil
              && decoded?.picks.last?.price == "12", "\(decoded?.picks.map(\.title) ?? [])")

        // 7. Words.
        check("minutes read well", Format.minutes(4.2) == "4 min" && Format.minutes(75) == "1 hr 15 min")
        check("miles read well", Format.distance(1609.344 * 2.04) == "2.0 mi")

        let allPassed = results.allSatisfy { $0["ok"] as? Bool == true }
        let report: [String: Any] = ["result": allPassed ? "all passed" : "failed", "checks": results]
        if let json = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("selftest.json")
            try? json.write(to: url)
        }
        return true
    }

    private static func bruteForce(cost: [[Double]], returnToStart: Bool) -> Double {
        var best = Double.infinity
        func go(_ order: [Int], _ left: [Int]) {
            if left.isEmpty {
                best = min(best, RouteSolver.totalCost(order, cost: cost, returnToStart: returnToStart))
                return
            }
            for (i, x) in left.enumerated() {
                var rest = left
                rest.remove(at: i)
                go(order + [x], rest)
            }
        }
        go([], Array(1..<cost.count))
        return best
    }

    /// A tiny feed message in the MTA's format, built by hand.
    private static func sampleFeed(route: String, stop: String, time: UInt64) -> Data {
        func varint(_ v: UInt64) -> [UInt8] {
            var v = v
            var out: [UInt8] = []
            repeat {
                var b = UInt8(v & 0x7F)
                v >>= 7
                if v != 0 { b |= 0x80 }
                out.append(b)
            } while v != 0
            return out
        }
        func field(_ n: Int, _ bytes: [UInt8]) -> [UInt8] { varint(UInt64(n << 3 | 2)) + varint(UInt64(bytes.count)) + bytes }
        func text(_ n: Int, _ s: String) -> [UInt8] { field(n, Array(s.utf8)) }
        let trip = text(1, "trip-1") + text(5, route)
        let event = varint(2 << 3 | 0) + varint(time)
        let stu = varint(1 << 3 | 0) + varint(4) + field(2, event) + text(4, stop)
        let update = field(1, trip) + field(2, stu)
        let entity = text(1, "e1") + field(3, update)
        return Data(field(1, text(1, "2.0")) + field(2, entity))
    }
}

/// Repeatable random numbers for the checks.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
