import CoreLocation
import Foundation
import MapKit

/// A place on the walk: a shop, a café, an address.
struct Place: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var address: String = ""
    var category: String = ""
    var lat: Double
    var lon: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }

    init(id: UUID = UUID(), name: String, address: String = "", category: String = "", coordinate: CLLocationCoordinate2D) {
        self.id = id
        self.name = name
        self.address = address
        self.category = category
        lat = coordinate.latitude
        lon = coordinate.longitude
    }

    init(item: MKMapItem) {
        let mark = item.placemark
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let area = mark.subLocality ?? mark.locality ?? ""
        self.init(name: item.name ?? street,
                  address: [street, area].filter { !$0.isEmpty }.joined(separator: ", "),
                  category: Place.label(for: item.pointOfInterestCategory),
                  coordinate: mark.coordinate)
    }

    var mapItem: MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = name
        return item
    }

    static func label(for category: MKPointOfInterestCategory?) -> String {
        guard let category else { return "" }
        return categoryInfo[category]?.label ?? ""
    }

    static let categoryInfo: [MKPointOfInterestCategory: (label: String, symbol: String)] = [
        .cafe: ("Coffee", "cup.and.saucer.fill"),
        .bakery: ("Bakery", "birthday.cake.fill"),
        .restaurant: ("Restaurant", "fork.knife"),
        .winery: ("Wine", "wineglass.fill"),
        .brewery: ("Brewery", "mug.fill"),
        .nightlife: ("Bar", "wineglass.fill"),
        .museum: ("Museum", "building.columns.fill"),
        .park: ("Park", "leaf.fill"),
        .library: ("Library", "books.vertical.fill"),
        .store: ("Shop", "bag.fill"),
        .foodMarket: ("Food market", "basket.fill"),
        .theater: ("Theatre", "theatermasks.fill"),
        .movieTheater: ("Cinema", "film.fill"),
        .fitnessCenter: ("Gym", "figure.run"),
        .publicTransport: ("Transport", "tram.fill"),
        .hotel: ("Hotel", "bed.double.fill"),
        .pharmacy: ("Pharmacy", "cross.case.fill")
    ]
}

/// One stretch of the walk, from one place to the next.
struct Leg: Identifiable {
    var id = UUID()
    var from: Place
    var to: Place
    var polyline: MKPolyline?
    var minutes: Double
    var metres: Double
    /// True when Maps couldn't give a route and the time is our own estimate.
    var estimated: Bool
}

struct WalkPlan {
    var start: Place
    var order: [Place]
    var legs: [Leg]
    var returnsToStart: Bool
    var made = Date()

    var minutes: Double { legs.reduce(0) { $0 + $1.minutes } }
    var metres: Double { legs.reduce(0) { $0 + $1.metres } }

    var summary: String { "\(Format.minutes(minutes)) · \(Format.distance(metres))" }
}

enum Format {
    static func minutes(_ value: Double) -> String {
        let m = max(1, Int(value.rounded()))
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) hr" : "\(h) hr \(r) min"
    }

    /// Walking distances in miles (it's New York), very short ones in feet.
    static func distance(_ metres: Double) -> String {
        let miles = metres / 1609.344
        return miles < 0.1 ? "\(Int((metres * 3.28084 / 10).rounded() * 10)) ft" : String(format: "%.1f mi", miles)
    }
}
