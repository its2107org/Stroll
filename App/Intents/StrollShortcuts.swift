import AppIntents
import Foundation

struct NextTrainsIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Trains"
    static let description = IntentDescription("Says when the next subway trains leave your nearest or home station.")

    @Parameter(title: "Station")
    var station: StationEntity?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let chosen: Station?
        if let station, let s = Subway.station(id: station.id) {
            chosen = s
        } else if let home = UserDefaults.standard.string(forKey: "homeStation"), let s = Subway.station(id: home) {
            chosen = s
        } else {
            chosen = Subway.nearest(to: LocationModel.shared.best).first
        }
        guard let chosen else { return .result(dialog: "I couldn't find a station.") }
        do {
            let board = try await TrainTimes.shared.board(for: chosen)
            return .result(dialog: "\(chosen.name). \(board.spoken)")
        } catch {
            return .result(dialog: "I couldn't reach the MTA's live times just now.")
        }
    }
}

struct PlanWalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Plan a Walk"
    static let description = IntentDescription("Opens Stroll to plan a walk between places.")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.show(.walk, detent: .large)
        return .result()
    }
}

struct WeekendPicksIntent: AppIntent {
    static let title: LocalizedStringResource = "Weekend Picks"
    static let description = IntentDescription("Shows things to do this weekend, picked for you.")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.show(.weekend, detent: .medium)
        return .result()
    }
}

struct AskStrollIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Stroll"
    static let description = IntentDescription("Asks Stroll about places, walks, trains or things to do.")
    static let openAppWhenRun = true

    @Parameter(title: "Question", requestValueDialog: "What would you like to ask?")
    var question: String

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.show(.ask, detent: .large)
        Chat.shared.send(question)
        return .result()
    }
}

struct StrollShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextTrainsIntent(), phrases: [
            "Next train in \(.applicationName)",
            "Train times in \(.applicationName)"
        ], shortTitle: "Next Trains", systemImageName: "tram.fill")
        AppShortcut(intent: PlanWalkIntent(), phrases: [
            "Plan a walk in \(.applicationName)",
            "Plan a route in \(.applicationName)"
        ], shortTitle: "Plan a Walk", systemImageName: "figure.walk")
        AppShortcut(intent: WeekendPicksIntent(), phrases: [
            "What's on this weekend in \(.applicationName)",
            "Weekend picks in \(.applicationName)"
        ], shortTitle: "Weekend Picks", systemImageName: "sparkles")
        AppShortcut(intent: AskStrollIntent(), phrases: [
            "Ask \(.applicationName)"
        ], shortTitle: "Ask Stroll", systemImageName: "bubble.left.and.text.bubble.right.fill")
    }
}
