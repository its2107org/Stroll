import CoreLocation
import Foundation
import MapKit
import Observation

/// The walk Ian is putting together: the places, the best order, and the route between them.
@MainActor
@Observable
final class Planner {
    static let shared = Planner()

    struct Saved: Codable {
        var stops: [Place] = []
        var start: Place?
        var returnToStart = false
        var keepOrder = false
    }

    var stops: [Place] = [] { didSet { save() } }
    /// Nil means "from where I am now".
    var start: Place? { didSet { save() } }
    var returnToStart = false { didSet { save() } }
    var keepOrder = false { didSet { save() } }

    private(set) var plan: WalkPlan?
    private(set) var isPlanning = false
    private(set) var problem: String?
    private(set) var suggestions: [Suggestion] = []
    private(set) var isFindingSuggestions = false
    /// Bumps whenever a new plan is ready, so the map can zoom to it.
    private(set) var planRevision = 0

    @ObservationIgnored private var loading = false
    @ObservationIgnored private var etaCache: [String: Double] = [:]
    @ObservationIgnored private var planTask: Task<Void, Never>?

    private init() {
        loading = true
        if !Demo.isOn, !SelfTest.isRequested, let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            stops = saved.stops
            start = saved.start
            returnToStart = saved.returnToStart
            keepOrder = saved.keepOrder
        }
        loading = false
    }

    // MARK: Editing

    func add(_ place: Place, replan: Bool = true) {
        guard !stops.contains(where: { $0.name == place.name && $0.location.distance(from: place.location) < 40 }) else { return }
        stops.append(place)
        suggestions.removeAll { $0.place.name == place.name }
        if replan { schedulePlan() }
    }

    func remove(_ id: UUID) {
        stops.removeAll { $0.id == id }
        if stops.isEmpty { clearPlan() } else { schedulePlan() }
    }

    func move(from source: IndexSet, to destination: Int) {
        // Moving a stop by hand means Ian wants this order.
        var list = displayOrder
        list.move(fromOffsets: source, toOffset: destination)
        stops = list
        keepOrder = true
        schedulePlan()
    }

    func clear() {
        stops = []
        start = nil
        clearPlan()
    }

    func startHere(_ place: Place) {
        stops.removeAll { $0.id == place.id }
        if let old = start { stops.insert(old, at: 0) }
        start = place
        schedulePlan()
    }

    func startFromCurrentLocation() {
        if let old = start { stops.insert(old, at: 0) }
        start = nil
        schedulePlan()
    }

    private func clearPlan() {
        planTask?.cancel()
        plan = nil
        suggestions = []
        problem = nil
        isPlanning = false
    }

    /// Stops in the order they'll be walked (once planned), otherwise as added.
    var displayOrder: [Place] {
        guard let plan, Set(plan.order.map(\.id)) == Set(stops.map(\.id)) else { return stops }
        return plan.order
    }

    func leg(arrivingAt place: Place) -> Leg? { plan?.legs.first { $0.to.id == place.id } }

    var startPlace: Place {
        start ?? Place(name: "Current location", coordinate: LocationModel.shared.best)
    }

    // MARK: Planning

    /// Re-plans shortly, so quick edits in a row only cost one round of directions.
    func schedulePlan() {
        planTask?.cancel()
        guard !stops.isEmpty else { clearPlan(); return }
        isPlanning = true
        planTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await makePlan()
        }
    }

    /// Plans now and waits for the answer (used by the chat and Siri).
    @discardableResult
    func planNow() async -> WalkPlan? {
        planTask?.cancel()
        guard !stops.isEmpty else { clearPlan(); return nil }
        isPlanning = true
        await makePlan()
        return plan
    }

    private func makePlan() async {
        let start = startPlace
        let places = stops
        problem = nil
        let points = [start] + places

        // 1. Pick the order: Maps' own walking times for small walks, the street-grid guess for big ones.
        let order: [Int]
        if keepOrder || places.count == 1 {
            order = Array(1...places.count)
        } else {
            var cost = points.map { a in points.map { b in RouteSolver.gridMinutes(a.coordinate, b.coordinate) } }
            if points.count <= 5 {
                cost = await refine(cost, points: points)
                guard !Task.isCancelled else { return }
            }
            order = RouteSolver.bestOrder(cost: cost, returnToStart: returnToStart)
        }
        let ordered = order.map { points[$0] }

        // 2. Ask Maps for the walking route of each leg.
        var pairs = zip([start] + ordered, ordered).map { ($0, $1) }
        if returnToStart, let last = ordered.last { pairs.append((last, start)) }
        var found: [(Int, Leg)] = []
        await withTaskGroup(of: (Int, Leg).self) { group in
            for (i, pair) in pairs.enumerated() {
                let (a, b) = pair
                group.addTask { (i, await Planner.walkingLeg(from: a, to: b)) }
            }
            for await item in group { found.append(item) }
        }
        let legs = found.sorted { $0.0 < $1.0 }.map(\.1)
        guard !Task.isCancelled else { return }
        if legs.allSatisfy(\.estimated) { problem = "Maps isn't answering, so times are estimates." }
        plan = WalkPlan(start: start, order: ordered, legs: legs, returnsToStart: returnToStart)
        isPlanning = false
        planRevision += 1
        Task { await findSuggestions() }
    }

    /// Swaps the grid guesses for Maps' own walking times where it answers.
    private func refine(_ guess: [[Double]], points: [Place]) async -> [[Double]] {
        var cost = guess
        var wanted: [(Int, Int, Place, Place)] = []
        for i in points.indices {
            for j in points.indices where i != j {
                if let cached = etaCache[Self.key(points[i], points[j])] {
                    cost[i][j] = cached
                } else {
                    wanted.append((i, j, points[i], points[j]))
                }
            }
        }
        var answers: [(Int, Int, Double?)] = []
        await withTaskGroup(of: (Int, Int, Double?).self) { group in
            for (i, j, a, b) in wanted {
                group.addTask { (i, j, await Planner.eta(from: a, to: b)) }
            }
            for await answer in group { answers.append(answer) }
        }
        for (i, j, minutes) in answers {
            guard let minutes else { continue }
            cost[i][j] = minutes
            etaCache[Self.key(points[i], points[j])] = minutes
        }
        return cost
    }

    nonisolated private static func key(_ a: Place, _ b: Place) -> String {
        String(format: "%.5f,%.5f>%.5f,%.5f", a.lat, a.lon, b.lat, b.lon)
    }

    nonisolated private static func request(from a: Place, to b: Place) -> MKDirections.Request {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: a.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: b.coordinate))
        request.transportType = .walking
        return request
    }

    nonisolated private static func eta(from a: Place, to b: Place) async -> Double? {
        guard let response = try? await MKDirections(request: request(from: a, to: b)).calculateETA() else { return nil }
        return response.expectedTravelTime / 60
    }

    nonisolated static func walkingLeg(from a: Place, to b: Place) async -> Leg {
        if a.location.distance(from: b.location) < 25 {
            return Leg(from: a, to: b, polyline: nil, minutes: 0, metres: 0, estimated: false)
        }
        if let response = try? await MKDirections(request: request(from: a, to: b)).calculate(),
           let route = response.routes.min(by: { $0.expectedTravelTime < $1.expectedTravelTime }) {
            return Leg(from: a, to: b, polyline: route.polyline, minutes: route.expectedTravelTime / 60,
                       metres: route.distance, estimated: false)
        }
        let metres = RouteSolver.gridMetres(a.coordinate, b.coordinate)
        var coords = [a.coordinate, b.coordinate]
        return Leg(from: a, to: b, polyline: MKPolyline(coordinates: &coords, count: 2),
                   minutes: metres / RouteSolver.metresPerMinute, metres: metres, estimated: true)
    }

    // MARK: Along the way

    func findSuggestions() async {
        guard let plan, !plan.legs.isEmpty else { suggestions = []; return }
        isFindingSuggestions = true
        let found = await AlongTheWay.find(plan: plan, likes: Taste.shared.alongTheWay, avoiding: stops + [plan.start])
        guard self.plan?.made == plan.made else { return }
        suggestions = found
        isFindingSuggestions = false
    }

    // MARK: Open in Maps

    /// Turn-by-turn walking directions in Maps to the next place on the walk.
    func openNextInMaps() {
        guard let first = displayOrder.first else { return }
        let options = [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking]
        if start == nil {
            first.mapItem.openInMaps(launchOptions: options)
        } else {
            MKMapItem.openMaps(with: [startPlace.mapItem, first.mapItem], launchOptions: options)
        }
    }

    // MARK: Saving

    private static var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("walk.json")
    }

    private func save() {
        guard !loading, !Demo.isOn, !SelfTest.isRequested else { return }
        let saved = Saved(stops: stops, start: start, returnToStart: returnToStart, keepOrder: keepOrder)
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: Self.fileURL, options: .atomic) }
    }
}
