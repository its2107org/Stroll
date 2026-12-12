import Foundation
import Observation

/// What Ian likes: used for stops along the way, the weekend picks and the chat.
@MainActor
@Observable
final class Taste {
    static let shared = Taste()

    /// A kind of place that can be suggested along a walk.
    struct Interest: Codable, Identifiable, Hashable, Sendable {
        var id: String
        var label: String
        var query: String
        var symbol: String
        var on: Bool
    }

    static let defaultInterests: [Interest] = [
        .init(id: "coffee", label: "Coffee", query: "coffee", symbol: "cup.and.saucer.fill", on: true),
        .init(id: "bakery", label: "Bakery", query: "bakery", symbol: "birthday.cake.fill", on: true),
        .init(id: "wine", label: "Wine shop", query: "wine shop", symbol: "wineglass.fill", on: true),
        .init(id: "winebar", label: "Wine bar", query: "wine bar", symbol: "wineglass", on: true),
        .init(id: "books", label: "Bookshop", query: "bookstore", symbol: "books.vertical.fill", on: true),
        .init(id: "gallery", label: "Gallery", query: "art gallery", symbol: "photo.artframe", on: true),
        .init(id: "museum", label: "Museum", query: "museum", symbol: "building.columns.fill", on: false),
        .init(id: "market", label: "Food shop", query: "specialty food market", symbol: "basket.fill", on: true),
        .init(id: "park", label: "Park", query: "park", symbol: "leaf.fill", on: false),
        .init(id: "icecream", label: "Ice cream", query: "ice cream", symbol: "snowflake", on: false),
        .init(id: "concept", label: "New shops", query: "concept store", symbol: "bag.fill", on: false)
    ]

    /// Ian's interests. He can edit them in Settings.
    static let defaultLikes = [
        "Wine: tastings, wine bars, good shops",
        "AI and technology talks",
        "Business, venture capital and start-up events",
        "New consumer brands, pop-ups and shop openings",
        "New restaurants, cafés and bakeries",
        "Books, author talks and long-form journalism",
        "Classics, history and ideas",
        "Art exhibitions and galleries"
    ]

    struct Saved: Codable {
        var interests: [Interest]
        var likes: [String]
        var home: String
        var lovedPicks: [String]
        var skippedPicks: [String]
    }

    var interests: [Interest] = Taste.defaultInterests { didSet { save() } }
    var likes: [String] = Taste.defaultLikes { didSet { save() } }
    var home = "Upper East Side (Lenox Hill), Manhattan" { didSet { save() } }
    /// Weekend picks Ian liked or waved away, so later picks get closer to his taste.
    var lovedPicks: [String] = [] { didSet { save() } }
    var skippedPicks: [String] = [] { didSet { save() } }

    var alongTheWay: [Interest] { interests.filter(\.on) }

    @ObservationIgnored private var loading = false
    private static let key = "taste"

    private init() {
        guard !Demo.isOn, !SelfTest.isRequested,
              let data = UserDefaults.standard.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        loading = true
        var merged = saved.interests
        for extra in Self.defaultInterests where !merged.contains(where: { $0.id == extra.id }) { merged.append(extra) }
        interests = merged
        likes = saved.likes
        home = saved.home
        lovedPicks = saved.lovedPicks
        skippedPicks = saved.skippedPicks
        loading = false
    }

    private func save() {
        guard !loading, !Demo.isOn, !SelfTest.isRequested else { return }
        let saved = Saved(interests: interests, likes: likes, home: home,
                          lovedPicks: Array(lovedPicks.suffix(40)), skippedPicks: Array(skippedPicks.suffix(40)))
        if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// A short description of Ian for Claude.
    var profile: String {
        var lines = ["Ian lives on the \(home). He works in consumer investing (next-generation consumer brands and multi-unit chains) and has a classics degree. He writes in UK English."]
        lines.append("Things he likes: " + likes.joined(separator: "; ") + ".")
        if !lovedPicks.isEmpty { lines.append("Past picks he liked: " + lovedPicks.suffix(12).joined(separator: "; ") + ".") }
        if !skippedPicks.isEmpty { lines.append("Past picks he wasn't interested in: " + skippedPicks.suffix(12).joined(separator: "; ") + ".") }
        return lines.joined(separator: "\n")
    }
}
