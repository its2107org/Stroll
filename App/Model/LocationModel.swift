import CoreLocation
import Foundation
import Observation

/// Where Ian is right now.
@MainActor
@Observable
final class LocationModel: NSObject, CLLocationManagerDelegate {
    static let shared = LocationModel()

    /// Lenox Hill, used until the phone says where Ian is (and in screenshots).
    nonisolated static let fallback = CLLocationCoordinate2D(latitude: 40.7681, longitude: -73.9596)

    private(set) var coordinate: CLLocationCoordinate2D?
    private(set) var authorisation: CLAuthorizationStatus = .notDetermined

    @ObservationIgnored private let manager = CLLocationManager()

    var best: CLLocationCoordinate2D { coordinate ?? Self.fallback }
    var isKnown: Bool { coordinate != nil }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
        manager.activityType = .fitness
        authorisation = manager.authorizationStatus
        if !Demo.isOn, let last = manager.location?.coordinate { coordinate = last }
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    /// Used by screenshots and self-checks.
    func pretend(_ coordinate: CLLocationCoordinate2D) { self.coordinate = coordinate }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last, last.horizontalAccuracy >= 0, last.horizontalAccuracy < 200 else { return }
        let c = last.coordinate
        Task { @MainActor in
            guard !Demo.isOn else { return }
            self.coordinate = c
            Home.noteLocation(c)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorisation = status
            if status == .authorizedWhenInUse || status == .authorizedAlways { self.manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

/// Remembers the station nearest Ian for the widgets.
@MainActor
enum Home {
    private static var lastSaved: CLLocationCoordinate2D?

    static func noteLocation(_ coordinate: CLLocationCoordinate2D) {
        if let lastSaved, CLLocation(latitude: lastSaved.latitude, longitude: lastSaved.longitude)
            .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) < 150 { return }
        lastSaved = coordinate
        guard let nearest = Subway.nearest(to: coordinate).first else { return }
        var snapshot = WidgetSnapshot.load()
        guard snapshot.nearestStationID != nearest.id else { return }
        snapshot.nearestStationID = nearest.id
        snapshot.updated = .now
        snapshot.save()
        WidgetRefresh.reload()
    }
}
