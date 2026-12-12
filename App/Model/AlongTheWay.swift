import CoreLocation
import Foundation
import MapKit

/// Something worth a short detour on the walk.
struct Suggestion: Identifiable, Hashable {
    var place: Place
    var kind: Taste.Interest
    /// Extra minutes it adds, there and back.
    var detour: Double
    var id: UUID { place.id }
}

/// Looks for places Ian likes close to the route.
enum AlongTheWay {
    /// How far off the route (metres) still counts as "on the way".
    static let reach = 160.0

    static func find(plan: WalkPlan, likes: [Taste.Interest], avoiding: [Place]) async -> [Suggestion] {
        let lines = plan.legs.compactMap(\.polyline)
        guard !lines.isEmpty, !likes.isEmpty else { return [] }
        let perMetre = MKMapPointsPerMeterAtLatitude(plan.start.lat)
        var rect = lines.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
        rect = rect.insetBy(dx: -reach * perMetre, dy: -reach * perMetre)
        // A very short walk still gets a sensible search area.
        let minSize = 600 * perMetre
        if rect.size.width < minSize { rect = rect.insetBy(dx: -(minSize - rect.size.width) / 2, dy: 0) }
        if rect.size.height < minSize { rect = rect.insetBy(dx: 0, dy: -(minSize - rect.size.height) / 2) }
        let region = MKCoordinateRegion(rect)

        var found: [Suggestion] = []
        await withTaskGroup(of: [Suggestion].self) { group in
            for interest in likes.prefix(8) {
                group.addTask {
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = interest.query
                    request.region = region
                    request.resultTypes = .pointOfInterest
                    guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
                    return response.mapItems.compactMap { item in
                        var place = Place(item: item)
                        let off = distance(from: place.coordinate, to: lines)
                        guard off <= reach else { return nil }
                        if place.category.isEmpty || place.category == "Shop" { place.category = interest.label }
                        return Suggestion(place: place, kind: interest, detour: max(1, (2 * off) / RouteSolver.metresPerMinute))
                    }
                }
            }
            for await list in group { found += list }
        }

        // Drop repeats and places already on the walk.
        var seen = Set<String>()
        found = found.filter { s in
            let key = s.place.name.lowercased()
            guard !avoiding.contains(where: { $0.name.lowercased() == key || $0.location.distance(from: s.place.location) < 20 }) else { return false }
            return seen.insert(key).inserted
        }

        // Closest first, but take turns between kinds so it isn't all coffee.
        var byKind: [String: [Suggestion]] = [:]
        for s in found.sorted(by: { $0.detour < $1.detour }) { byKind[s.kind.id, default: []].append(s) }
        var mixed: [Suggestion] = []
        let kinds = likes.map(\.id).filter { byKind[$0] != nil }
        while mixed.count < 12, byKind.values.contains(where: { !$0.isEmpty }) {
            for kind in kinds where !(byKind[kind]?.isEmpty ?? true) {
                mixed.append(byKind[kind]!.removeFirst())
                if mixed.count == 12 { break }
            }
        }
        return mixed
    }

    /// Shortest distance in metres from a point to any of the lines.
    static func distance(from coordinate: CLLocationCoordinate2D, to lines: [MKPolyline]) -> Double {
        let p = MKMapPoint(coordinate)
        let perMetre = MKMapPointsPerMeterAtLatitude(coordinate.latitude)
        var best = Double.infinity
        for line in lines {
            let points = line.points()
            let count = line.pointCount
            guard count > 0 else { continue }
            if count == 1 { best = min(best, p.distance(to: points[0])); continue }
            for i in 0..<(count - 1) {
                let a = points[i], b = points[i + 1]
                let dx = b.x - a.x, dy = b.y - a.y
                let lengthSquared = dx * dx + dy * dy
                var t = lengthSquared == 0 ? 0 : ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
                t = min(1, max(0, t))
                let mapDistance = hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
                best = min(best, mapDistance / perMetre)
            }
        }
        return best
    }
}
