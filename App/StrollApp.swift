import AppIntents
import BackgroundTasks
import CoreLocation
import Observation
import SwiftUI
import UserNotifications
import WidgetKit

@main
struct StrollApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .task {
                    if await SelfTest.runIfRequested() { return }
                    await Demo.runIfRequested()
                    guard !Demo.isOn else { return }
                    LocationModel.shared.start()
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                    await WeekendPicks.shared.armReminder()
                    WeekendPicks.scheduleBackgroundSearch()
                    WeekendPicks.shared.writeSnapshot()
                    await WeekendPicks.shared.refreshIfDue()
                }
                .onOpenURL { Router.shared.open($0) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard !Demo.isOn, !SelfTest.isRequested else { return }
            switch phase {
            case .active:
                LocationModel.shared.start()
                Task { await WeekendPicks.shared.refreshIfDue() }
            case .background:
                LocationModel.shared.stop()
                WeekendPicks.scheduleBackgroundSearch()
            default:
                break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        WeekendPicks.registerBackgroundSearch()
        StrollShortcuts.updateAppShortcutParameters()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.notification.request.content.userInfo["open"] as? String == "weekend" {
            await MainActor.run { Router.shared.show(.weekend) }
        }
    }
}

enum WidgetRefresh {
    static func reload() { WidgetCenter.shared.reloadAllTimelines() }
}

enum Theme {
    /// A deep park green.
    static let accent = Color("AccentColor")
}

/// Which part of the app is showing, and how far the panel is pulled up.
@MainActor
@Observable
final class Router {
    static let shared = Router()

    enum Section: String, CaseIterable, Identifiable {
        case walk, subway, weekend, ask
        var id: String { rawValue }
        var title: String {
            switch self {
            case .walk: "Walk"
            case .subway: "Subway"
            case .weekend: "Weekend"
            case .ask: "Ask"
            }
        }
        var symbol: String {
            switch self {
            case .walk: "figure.walk"
            case .subway: "tram.fill"
            case .weekend: "sparkles"
            case .ask: "bubble.left.and.text.bubble.right.fill"
            }
        }
    }

    enum Sheet: Identifiable, Hashable {
        case settings
        case pick(String)
        var id: String {
            switch self {
            case .settings: "settings"
            case .pick(let id): "pick-\(id)"
            }
        }
    }

    var section: Section = .walk
    var detent: PresentationDetent = Router.small
    var sheet: Sheet?
    /// A place the map should fly to.
    var focus: FocusPoint?
    var selectedStationID: String?

    static let small = PresentationDetent.height(200)

    func show(_ section: Section, detent: PresentationDetent? = nil) {
        self.section = section
        if let detent { self.detent = detent } else if self.detent == Self.small { self.detent = .medium }
    }

    func fly(to coordinate: CLLocationCoordinate2D) {
        focus = FocusPoint(coordinate)
    }

    func open(_ url: URL) {
        guard url.scheme == "stroll" else { return }
        switch url.host {
        case "subway": show(.subway)
        case "weekend": show(.weekend)
        case "ask": show(.ask, detent: .large)
        case "walk": show(.walk)
        case "station":
            show(.subway)
            if let id = url.pathComponents.dropFirst().first, let station = Subway.station(id: id) {
                selectedStationID = id
                fly(to: station.coordinate)
            }
        default: break
        }
    }
}

/// A coordinate the map can watch for changes.
struct FocusPoint: Equatable {
    var latitude: Double
    var longitude: Double
    var stamp = UUID()
    init(_ c: CLLocationCoordinate2D) { latitude = c.latitude; longitude = c.longitude }
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
