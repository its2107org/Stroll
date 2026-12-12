import CoreLocation
import Foundation
import MapKit
import Observation

/// A message in the Ask screen.
struct ChatMessage: Identifiable, Hashable {
    enum Role { case ian, claude, action }
    var id = UUID()
    var role: Role
    var text: String
    /// For actions: the button to show.
    var button: ChatButton?
}

enum ChatButton: Hashable {
    case showWalk
    case showWeekend
    case showSubway
}

/// The chat with Claude, which can search the web, find places, build the walk and check trains.
@MainActor
@Observable
final class Chat {
    static let shared = Chat()

    var messages: [ChatMessage] = []
    private(set) var isThinking = false
    private(set) var status = ""
    var draft = ""

    @ObservationIgnored private var history: [[String: Any]] = []
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runBase = 0
    /// Places Claude found, so it can add them by id.
    @ObservationIgnored private var found: [String: Place] = [:]

    func reset() {
        task?.cancel()
        messages = []
        history = []
        found = [:]
        isThinking = false
        status = ""
    }

    func send(_ text: String? = nil) {
        let words = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !isThinking else { return }
        draft = ""
        messages.append(.init(role: .ian, text: words))
        let base = history.count
        history.append(["role": "user", "content": words])
        isThinking = true
        status = "Thinking"
        Claude.warmUp()
        task = Task { await run(base: base) }
    }

    func stop() {
        task?.cancel()
        rollBack()
        isThinking = false
        status = ""
    }

    /// Drops a half-finished turn so the next question starts cleanly.
    private func rollBack() {
        guard history.count > runBase else { return }
        let lastRole = history.last?["role"] as? String
        if lastRole != "assistant" || hasOpenToolCalls { history = Array(history.prefix(runBase)) }
    }

    private var hasOpenToolCalls: Bool {
        guard let content = history.last?["content"] as? [[String: Any]] else { return false }
        return content.contains { $0["type"] as? String == "tool_use" }
    }

    private func run(base: Int) async {
        runBase = base
        defer { isThinking = false; status = "" }
        do {
            for _ in 0..<12 {
                let body: [String: Any] = [
                    "model": Claude.sonnet,
                    "max_tokens": 6000,
                    "system": system(),
                    "tools": tools,
                    "messages": history,
                    "output_config": ["effort": "low"]
                ]
                let response = try await Claude.send(body, followPauses: false)
                guard !Task.isCancelled else { return }
                let content = response["content"] as? [[String: Any]] ?? []
                // A paused turn carries on in the next reply; keep it as one assistant turn.
                if let last = history.last, last["role"] as? String == "assistant",
                   let earlier = last["content"] as? [[String: Any]] {
                    history[history.count - 1] = ["role": "assistant", "content": earlier + content]
                } else {
                    history.append(["role": "assistant", "content": content])
                }
                let text = Claude.text(of: response).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { messages.append(.init(role: .claude, text: Self.tidy(text))) }
                let stop = response["stop_reason"] as? String
                if stop == "pause_turn" {
                    status = "Searching the web"
                    continue
                }

                let calls = content.filter { $0["type"] as? String == "tool_use" }
                guard stop == "tool_use", !calls.isEmpty else { return }
                var results: [[String: Any]] = []
                for call in calls {
                    let name = call["name"] as? String ?? ""
                    let input = call["input"] as? [String: Any] ?? [:]
                    let output = await perform(name, input)
                    results.append(["type": "tool_result", "tool_use_id": call["id"] as? String ?? "", "content": output])
                }
                history.append(["role": "user", "content": results])
                status = "Thinking"
            }
            rollBack()
        } catch {
            guard !Task.isCancelled else { return }
            // Keep the conversation consistent so Ian can just try again.
            history = Array(history.prefix(base))
            messages.append(.init(role: .action, text: error.localizedDescription))
        }
    }

    static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
    }

    // MARK: Context

    private func system() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "EEEE d MMMM yyyy, h:mm a"
        let location = LocationModel.shared
        let here = location.best
        let station = Subway.nearest(to: here).first
        let planner = Planner.shared
        var walk = "Ian's walk is empty."
        if !planner.stops.isEmpty {
            let list = planner.displayOrder.enumerated().map { "\($0.offset + 1). \($0.element.name)\($0.element.address.isEmpty ? "" : " (\($0.element.address))")" }
            walk = "Ian's walk starts at \(planner.start?.name ?? "his current location") and has these stops:\n" + list.joined(separator: "\n")
            if let plan = planner.plan { walk += "\nPlanned: \(plan.summary)\(plan.returnsToStart ? ", back to the start" : "")." }
        }
        var weekend = ""
        if let batch = WeekendPicks.shared.batch {
            weekend = "This weekend's picks (\(batch.weekendLabel)): " + batch.picks.prefix(14).map { "\($0.title), \($0.when), \($0.venue)" }.joined(separator: "; ")
        }
        let stationLine = station.map { ", nearest subway \($0.name) (\($0.routes.map(Subway.display).joined(separator: " ")))" } ?? ""
        return """
        You are the assistant inside Stroll, Ian's walking app for New York City. Help him plan walks \
        between shops and places, suggest things on the way, answer questions about places, the \
        subway and what's on. Use the tools: find_places to look places up on the map, add_to_walk to \
        put places on his walk (the app then works out the best walking order), next_trains for live \
        subway times, and web_search for opening hours, reviews, news and events.

        Answer briefly and plainly: a few short lines or a short list. No hype, no filler, no closing \
        offers. UK English spelling. Give walking times in minutes. Use **bold** only for place names.

        It is \(f.string(from: .now)) in New York.
        Ian is \(location.isKnown ? "at" : "probably near") \(String(format: "%.5f, %.5f", here.latitude, here.longitude))\(stationLine).
        \(walk)
        \(weekend)

        \(Taste.shared.profile)
        """
    }

    // MARK: Tools

    private var tools: [[String: Any]] {
        let findPlaces: [String: Any] = [
            "name": "find_places",
            "description": "Look up shops, restaurants, cafés or any place on the map, near Ian or near a named area. Returns names, addresses, ids and walking minutes from Ian.",
            "input_schema": Self.schema([
                "query": Self.text("What to look for, e.g. 'Aesop', 'natural wine shop', 'bagels'."),
                "near": Self.text("Optional area or address to search around, e.g. 'SoHo' or 'Madison Ave and 72nd St'.")
            ], required: ["query"])
        ]
        let placeItem: [String: Any] = [
            "type": "object",
            "properties": ["id": Self.text(""), "name": Self.text(""), "address": Self.text("")] as [String: Any]
        ]
        let addToWalk: [String: Any] = [
            "name": "add_to_walk",
            "description": "Add places to Ian's walk. Use ids from find_places when you have them; otherwise give a name and address and the app looks it up. The app then plans the best walking order and returns it.",
            "input_schema": Self.schema([
                "places": ["type": "array", "items": placeItem] as [String: Any],
                "replace": ["type": "boolean", "description": "True to start a fresh walk instead of adding to the current one."] as [String: Any],
                "back_to_start": ["type": "boolean", "description": "True if the walk should end where it began."] as [String: Any]
            ], required: ["places"])
        ]
        let removeFromWalk: [String: Any] = [
            "name": "remove_from_walk",
            "description": "Take places off Ian's walk by name.",
            "input_schema": Self.schema([
                "names": ["type": "array", "items": ["type": "string"] as [String: Any]] as [String: Any]
            ], required: ["names"])
        ]
        let nextTrains: [String: Any] = [
            "name": "next_trains",
            "description": "Live subway arrival times at the station nearest Ian, or at a named station.",
            "input_schema": Self.schema(["station": Self.text("Optional station name, e.g. '68 St-Hunter College'.")], required: [])
        ]
        let refresh: [String: Any] = [
            "name": "refresh_weekend_picks",
            "description": "Search again for things to do this weekend (takes about a minute). Only when Ian asks.",
            "input_schema": Self.schema([:], required: [])
        ]
        return [Claude.webSearchTool(maxUses: 4), findPlaces, addToWalk, removeFromWalk, nextTrains, refresh]
    }

    private static func text(_ description: String) -> [String: Any] {
        description.isEmpty ? ["type": "string"] : ["type": "string", "description": description]
    }

    private static func schema(_ properties: [String: Any], required: [String]) -> [String: Any] {
        ["type": "object", "properties": properties, "required": required]
    }

    private func perform(_ name: String, _ input: [String: Any]) async -> String {
        switch name {
        case "find_places":
            status = "Looking on the map"
            return await findPlaces(query: input["query"] as? String ?? "", near: input["near"] as? String)
        case "add_to_walk":
            status = "Planning your walk"
            return await addToWalk(input)
        case "remove_from_walk":
            let names = (input["names"] as? [String] ?? []).map { $0.lowercased() }
            let planner = Planner.shared
            let gone = planner.stops.filter { s in names.contains { s.name.lowercased().contains($0) || $0.contains(s.name.lowercased()) } }
            for stop in gone { planner.remove(stop.id) }
            let plan = await planner.planNow()
            if !gone.isEmpty { messages.append(.init(role: .action, text: "Took \(gone.map(\.name).joined(separator: ", ")) off your walk", button: .showWalk)) }
            return gone.isEmpty ? "None of those are on the walk." : "Removed \(gone.map(\.name).joined(separator: ", ")). " + describe(plan)
        case "next_trains":
            status = "Checking trains"
            let station = (input["station"] as? String).flatMap(Subway.find) ?? Subway.nearest(to: LocationModel.shared.best).first
            guard let station else { return "No station found." }
            do {
                let board = try await TrainTimes.shared.board(for: station)
                Router.shared.selectedStationID = station.id
                messages.append(.init(role: .action, text: "Live trains at \(station.name)", button: .showSubway))
                return "\(station.name) (\(station.routes.map(Subway.display).joined(separator: " "))): \(board.spoken)"
            } catch {
                return "Couldn't reach the MTA's live times just now."
            }
        case "refresh_weekend_picks":
            status = "Searching for this weekend"
            await WeekendPicks.shared.search()
            let picks = WeekendPicks.shared.batch?.picks ?? []
            messages.append(.init(role: .action, text: "\(picks.count) picks for this weekend", button: .showWeekend))
            return picks.map { "\($0.title), \($0.when), \($0.venue)" }.joined(separator: "\n")
        default:
            return "Unknown tool."
        }
    }

    private func findPlaces(query: String, near: String?) async -> String {
        var centre = LocationModel.shared.best
        if let near, !near.isEmpty, let area = await Self.search(near, around: centre, span: 0.25).first {
            centre = area.coordinate
        }
        let results = await Self.search(query, around: centre, span: 0.04)
        guard !results.isEmpty else { return "Nothing found for \(query)." }
        let here = LocationModel.shared.best
        return results.prefix(8).map { place in
            let id = String(found.count + 1)
            found[id] = place
            let minutes = RouteSolver.gridMinutes(here, place.coordinate)
            return "id \(id): \(place.name), \(place.address)\(place.category.isEmpty ? "" : " [\(place.category)]"), about \(Int(minutes.rounded())) min walk from Ian"
        }.joined(separator: "\n")
    }

    private func addToWalk(_ input: [String: Any]) async -> String {
        let planner = Planner.shared
        if input["replace"] as? Bool == true { planner.clear() }
        if let back = input["back_to_start"] as? Bool { planner.returnToStart = back }
        var added: [String] = []
        var missing: [String] = []
        for item in input["places"] as? [[String: Any]] ?? [] {
            if let id = item["id"] as? String, let place = found[id] {
                planner.add(place, replan: false)
                added.append(place.name)
                continue
            }
            let name = item["name"] as? String ?? ""
            let address = item["address"] as? String ?? ""
            let query = [name, address].filter { !$0.isEmpty }.joined(separator: ", ")
            if let place = await Self.search(query, around: LocationModel.shared.best, span: 0.2).first {
                var named = place
                if !name.isEmpty, place.name.lowercased() != name.lowercased(), !address.isEmpty { named.name = name }
                planner.add(named, replan: false)
                added.append(named.name)
            } else {
                missing.append(name)
            }
        }
        let plan = await planner.planNow()
        if !added.isEmpty {
            messages.append(.init(role: .action, text: "Added \(added.joined(separator: ", ")) · \(plan?.summary ?? "")", button: .showWalk))
        }
        var reply = describe(plan)
        if !missing.isEmpty { reply += "\nCouldn't find on the map: \(missing.joined(separator: ", "))." }
        return reply
    }

    private func describe(_ plan: WalkPlan?) -> String {
        guard let plan else { return "The walk is now empty." }
        let steps = plan.legs.map { "\($0.from.name) → \($0.to.name): \(Format.minutes($0.minutes))" }
        return "Best order planned. Total \(plan.summary).\n" + steps.joined(separator: "\n")
    }

    /// Searches the map near a point.
    nonisolated static func search(_ query: String, around centre: CLLocationCoordinate2D, span: Double) async -> [Place] {
        guard !query.isEmpty else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = MKCoordinateRegion(center: centre, span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span))
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.map(Place.init(item:))
    }
}
