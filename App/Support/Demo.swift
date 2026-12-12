import CoreLocation
import Foundation
import SwiftUI

/// Pretend data for screenshots (started with -StrollDemo). Nothing is saved.
@MainActor
enum Demo {
    nonisolated private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    nonisolated static var isOn: Bool { arguments.contains("-StrollDemo") }
    nonisolated static func flag(_ name: String) -> Bool { arguments.contains("-StrollDemo\(name)") }

    static func runIfRequested() async {
        guard isOn else { return }
        LocationModel.shared.pretend(LocationModel.fallback)
        let router = Router.shared
        let planner = Planner.shared
        if !flag("Empty") {
            planner.add(Place(name: "Aesop", address: "1070 Madison Ave", category: "Shop",
                              coordinate: .init(latitude: 40.77836, longitude: -73.96002)), replan: false)
            planner.add(Place(name: "Sherry-Lehmann", address: "505 Park Ave", category: "Wine",
                              coordinate: .init(latitude: 40.76372, longitude: -73.96995)), replan: false)
            planner.add(Place(name: "Sant Ambroeus", address: "1000 Madison Ave", category: "Coffee",
                              coordinate: .init(latitude: 40.77522, longitude: -73.96283)), replan: false)
            await planner.planNow()
        }
        WeekendPicks.shared.batch = sampleWeekend
        try? await Task.sleep(for: .milliseconds(300))
        router.detent = .medium
        if flag("Large") { router.detent = .large }
        if flag("Subway") { router.show(.subway, detent: .medium) }
        if flag("Weekend") { router.show(.weekend, detent: .medium) }
        if flag("Pick") {
            router.show(.weekend, detent: .medium)
            router.sheet = .pick("demo-2")
        }
        if flag("Ask") {
            Chat.shared.messages = sampleChat
            router.show(.ask, detent: .large)
        }
        if flag("Settings") { router.sheet = .settings }
    }

    static var sampleWeekend: PicksBatch {
        let w = WeekendPicks.weekend(for: .now)
        func pick(_ id: String, _ title: String, _ when: String, _ day: String, _ venue: String, _ cat: String, _ price: String,
                  _ note: String, _ lat: Double, _ lon: Double) -> Pick {
            var p = Pick(id: id, title: title, when: when, day: day, venue: venue, category: cat,
                         price: price, link: "https://example.com", note: note)
            p.lat = lat
            p.lon = lon
            return p
        }
        return PicksBatch(week: WeekendPicks.weekKey(for: .now), fetched: .now, weekendLabel: w.label, picks: [
            pick("demo-1", "Grower Champagne tasting", "Fri, 5–8pm", "Fri", "Wine shop, Madison Ave", "Wine", "Free",
                 "Six small producers, poured by the importer.", 40.7745, -73.9640),
            pick("demo-2", "Talk: what AI means for consumer brands", "Sat, 11am", "Sat", "92NY", "Talk", "$35",
                 "A founder and an investor in conversation.", 40.7830, -73.9527),
            pick("demo-3", "New bakery opening", "Sat, from 8am", "Sat", "Lexington Ave", "Food", "",
                 "Opened this week; laminated pastries and coffee.", 40.7712, -73.9590),
            pick("demo-4", "Roman portraits, new gallery", "Sun, 10am–5pm", "Sun", "The Met", "Art", "Pay what you wish",
                 "Recently re-hung Roman portrait busts.", 40.7794, -73.9632),
            pick("demo-5", "Author talk on long-form journalism", "Sun, 4pm", "Sun", "Bookshop, Upper West Side", "Books", "Free",
                 "Reading and Q&A.", 40.7870, -73.9754)
        ])
    }

    static var sampleChat: [ChatMessage] {
        [
            .init(role: .ian, text: "Plan a walk: Aesop on Madison, Sant Ambroeus and a good wine shop on the way"),
            .init(role: .action, text: "Added Aesop, Sant Ambroeus, Sherry-Lehmann · 34 min · 1.6 mi", button: .showWalk),
            .init(role: .claude, text: "Done. Best order from where you are:\n1. **Sherry-Lehmann**, 505 Park Ave (9 min)\n2. **Sant Ambroeus**, 1000 Madison Ave (15 min)\n3. **Aesop**, 1070 Madison Ave (4 min)\n\nAbout 30 minutes' walking in all."),
            .init(role: .ian, text: "Next downtown 6?"),
            .init(role: .action, text: "Live trains at 68 St-Hunter College", button: .showSubway),
            .init(role: .claude, text: "Downtown 6 trains from **68 St-Hunter College** in 3, 8 and 14 minutes. It's a 4-minute walk.")
        ]
    }
}
