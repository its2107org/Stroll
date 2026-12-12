import Foundation

/// What the widgets show. The app writes it; widgets only read it.
struct WidgetSnapshot: Codable, Sendable {
    struct PickRow: Codable, Identifiable, Hashable, Sendable {
        var id: String
        var title: String
        var when: String
        var venue: String
        var symbol: String
    }

    var updated = Date()
    /// The station Ian chose as home, and the one nearest where the app last saw him.
    var homeStationID: String?
    var nearestStationID: String?
    var picks: [PickRow] = []
    var weekendLabel = ""

    static let service = "stroll.widget"

    static func load() -> WidgetSnapshot {
        guard let data = SharedVault.read(service: service, account: "snapshot"),
              let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return snapshot
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        SharedVault.write(data, service: Self.service, account: "snapshot")
    }
}
