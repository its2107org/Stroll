import BackgroundTasks
import CoreLocation
import Foundation
import Observation
import UserNotifications

/// One thing to do at the weekend.
struct Pick: Codable, Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var title: String
    /// "Sat 7 Nov, 2–5pm"
    var when: String
    var day: String = ""
    var venue: String
    var address: String = ""
    var neighbourhood: String = ""
    var category: String
    var price: String = ""
    var link: String = ""
    var note: String = ""
    /// New York local date-time of the start and end, when known (for "Add to calendar").
    var start: String = ""
    var end: String = ""
    /// Where it is on the map, looked up after the search.
    var lat: Double?
    var lon: Double?

    var coordinate: CLLocationCoordinate2D? {
        guard let lat, let lon else { return nil }
        return .init(latitude: lat, longitude: lon)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, when, day, venue, address, neighbourhood, category, price, link, note, start, end, lat, lon
    }

    init(id: String = UUID().uuidString, title: String, when: String, day: String = "", venue: String, address: String = "",
         neighbourhood: String = "", category: String, price: String = "", link: String = "", note: String = "",
         start: String = "", end: String = "") {
        self.id = id; self.title = title; self.when = when; self.day = day; self.venue = venue; self.address = address
        self.neighbourhood = neighbourhood; self.category = category; self.price = price; self.link = link
        self.note = note; self.start = start; self.end = end
    }

    /// Lenient: Claude's answer may leave fields out or give a number where text is expected.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys) -> String {
            if let v = try? c.decodeIfPresent(String.self, forKey: k) { return v }
            if let v = try? c.decodeIfPresent(Double.self, forKey: k) { return v == v.rounded() ? String(Int(v)) : String(v) }
            return ""
        }
        id = s(.id).isEmpty ? UUID().uuidString : s(.id)
        title = s(.title); when = s(.when); day = s(.day); venue = s(.venue); address = s(.address)
        neighbourhood = s(.neighbourhood); category = s(.category); price = s(.price); link = s(.link)
        note = s(.note); start = s(.start); end = s(.end)
        lat = (try? c.decodeIfPresent(Double.self, forKey: .lat)) ?? nil
        lon = (try? c.decodeIfPresent(Double.self, forKey: .lon)) ?? nil
    }

    var symbol: String {
        let c = category.lowercased()
        if c.contains("wine") || c.contains("drink") { return "wineglass.fill" }
        if c.contains("food") || c.contains("restaurant") || c.contains("market") { return "fork.knife" }
        if c.contains("talk") || c.contains("idea") || c.contains("lecture") { return "mic.fill" }
        if c.contains("tech") { return "cpu" }
        if c.contains("business") || c.contains("start") { return "briefcase.fill" }
        if c.contains("book") { return "book.fill" }
        if c.contains("art") || c.contains("exhibit") || c.contains("museum") || c.contains("gallery") { return "photo.artframe" }
        if c.contains("music") || c.contains("concert") { return "music.note" }
        if c.contains("film") || c.contains("cinema") { return "film.fill" }
        if c.contains("theatre") || c.contains("theater") { return "theatermasks.fill" }
        if c.contains("shop") || c.contains("brand") || c.contains("pop") { return "bag.fill" }
        if c.contains("outdoor") || c.contains("walk") || c.contains("park") { return "leaf.fill" }
        return "sparkles"
    }

    var startDate: Date? { Pick.parse(start) }
    var endDate: Date? { Pick.parse(end) }

    static func parse(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime]
        if let d = full.date(from: text) { return d }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = TimeZone(identifier: "America/New_York")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let d = local.date(from: text) { return d }
        }
        return nil
    }
}

struct PicksBatch: Codable, Sendable {
    /// The Thursday this batch was searched for.
    var week: String
    var fetched: Date
    var weekendLabel: String
    var picks: [Pick]
}

/// Searches every Thursday for things Ian might like to do that weekend.
@MainActor
@Observable
final class WeekendPicks {
    static let shared = WeekendPicks()
    nonisolated static let taskID = "stroll.weekend"

    var batch: PicksBatch?
    private(set) var isSearching = false
    private(set) var problem: String?

    private init() {
        guard !Demo.isOn, !SelfTest.isRequested,
              let data = try? Data(contentsOf: Self.fileURL),
              let saved = try? JSONDecoder().decode(PicksBatch.self, from: data) else { return }
        batch = saved
    }

    // MARK: Which weekend

    nonisolated static var newYork: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        c.locale = Locale(identifier: "en_GB")
        return c
    }

    /// The Thursday that starts the current "weekend week" (Thursday to Wednesday).
    nonisolated static func thursday(for date: Date) -> Date {
        let c = newYork
        let start = c.startOfDay(for: date)
        let weekday = c.component(.weekday, from: start) // 1 = Sunday, 5 = Thursday
        let back = (weekday - 5 + 7) % 7
        return c.date(byAdding: .day, value: -back, to: start)!
    }

    nonisolated static func weekKey(for date: Date) -> String {
        let d = newYork.dateComponents([.year, .month, .day], from: thursday(for: date))
        return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }

    /// Friday to Sunday of the coming weekend, as words ("6–8 Nov") and as dates.
    nonisolated static func weekend(for date: Date) -> (label: String, friday: Date, sunday: Date) {
        let c = newYork
        let friday = c.date(byAdding: .day, value: 1, to: thursday(for: date))!
        let sunday = c.date(byAdding: .day, value: 2, to: friday)!
        func formatter(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.calendar = c
            f.timeZone = c.timeZone
            f.locale = Locale(identifier: "en_GB")
            f.dateFormat = format
            return f
        }
        let sameMonth = c.component(.month, from: friday) == c.component(.month, from: sunday)
        let first = formatter(sameMonth ? "d" : "d MMM").string(from: friday)
        return ("\(first)–\(formatter("d MMM").string(from: sunday))", friday, sunday)
    }

    /// The next Thursday at 7am in New York (when the search is due).
    nonisolated static func nextSearchTime(after date: Date) -> Date {
        let c = newYork
        var thursday = c.date(bySettingHour: 7, minute: 0, second: 0, of: Self.thursday(for: date))!
        if thursday <= date { thursday = c.date(byAdding: .day, value: 7, to: thursday)! }
        return thursday
    }

    /// True from Thursday 7am to Sunday, if this week's search hasn't been done.
    func isDue(now: Date = .now) -> Bool {
        let c = Self.newYork
        let weekday = c.component(.weekday, from: now)
        let thursdayMorning = c.date(bySettingHour: 7, minute: 0, second: 0, of: Self.thursday(for: now))!
        let inWindow = (weekday == 5 && now >= thursdayMorning) || weekday == 6 || weekday == 7 || weekday == 1
        return inWindow && batch?.week != Self.weekKey(for: now) && KeyStore.hasClaudeKey
    }

    // MARK: Searching

    func refreshIfDue() async {
        guard isDue(), !isSearching else { return }
        await search(notify: true)
    }

    func search(notify: Bool = false) async {
        guard !isSearching else { return }
        isSearching = true
        problem = nil
        defer { isSearching = false }
        let now = Date()
        let weekend = Self.weekend(for: now)
        do {
            let answer = try await Claude.searchThenAnswer(Answer.self, system: Self.system,
                                                           prompt: prompt(now: now, weekend: weekend),
                                                           maxSearches: 10, effort: "medium", maxTokens: 24000)
            var picks = answer.picks.filter { !$0.title.isEmpty }
            guard !picks.isEmpty else { problem = "Nothing turned up this time. Try again later."; return }
            picks = await Self.locate(picks)
            batch = PicksBatch(week: Self.weekKey(for: now), fetched: now, weekendLabel: weekend.label, picks: picks)
            save()
            writeSnapshot()
            if notify { await Self.announce(count: picks.count) }
        } catch {
            problem = error.localizedDescription
        }
    }

    struct Answer: Decodable { var picks: [Pick] }

    /// Finds each venue on the map, so picks can be shown there and added to a walk.
    static func locate(_ picks: [Pick]) async -> [Pick] {
        var out = picks
        var found: [(Int, Place?)] = []
        await withTaskGroup(of: (Int, Place?).self) { group in
            for (i, pick) in picks.enumerated() {
                let query = [pick.venue, pick.address].filter { !$0.isEmpty }.joined(separator: ", ")
                let words = query.isEmpty ? pick.title : query
                group.addTask { (i, await Chat.search(words, around: LocationModel.fallback, span: 0.3).first) }
            }
            for await item in group { found.append(item) }
        }
        for (i, place) in found {
            guard let place else { continue }
            out[i].lat = place.lat
            out[i].lon = place.lon
            if out[i].address.isEmpty { out[i].address = place.address }
        }
        return out
    }

    static let system = """
    You find things for Ian to do in New York City this coming weekend. Search the web for real, \
    dated events and openings. Only include something if you found a page showing it happens on \
    one of the weekend's dates (or runs through them), and give that page as the link. Prefer \
    Manhattan, especially within easy reach of the Upper East Side; good things elsewhere are fine.

    Write plainly. No hype, no adjectives like "stunning" or "must-see", no taglines. The note \
    is one short factual line on what it is (who is speaking, what is being poured, what is shown), \
    at most 15 words. UK English spelling.

    End your answer with one JSON object, and nothing after it, in exactly this shape:
    {"picks":[{"title":"","when":"Sat 7 Nov, 2–5pm","day":"Sat","venue":"","address":"street address, NYC","neighbourhood":"","category":"one of: Wine, Food, Talk, Tech, Business, Books, Art, Music, Film, Theatre, Shops, Outdoors, Other","price":"Free / $25 / Tickets from $40","link":"https://...","note":"","start":"2026-11-07T14:00","end":"2026-11-07T17:00"}]}
    Use New York local time for start and end (no time zone), and leave end empty if unknown.
    """

    private func prompt(now: Date, weekend: (label: String, friday: Date, sunday: Date)) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.timeZone = Self.newYork.timeZone
        f.dateFormat = "EEEE d MMMM yyyy"
        return """
        Today is \(f.string(from: now)). The weekend is Friday \(f.string(from: weekend.friday)) to Sunday \(f.string(from: weekend.sunday)).

        \(Taste.shared.profile)

        Find 10 to 14 things he'd enjoy this weekend, spread across his interests and across Friday \
        evening, Saturday and Sunday. Mix one-off events (talks, tastings, launches, openings, \
        screenings) with a few new places worth a visit that opened recently. Skip anything sold out \
        and anything aimed at children. Order them by day and time.
        """
    }

    // MARK: Feedback

    func love(_ pick: Pick) {
        let entry = "\(pick.title) (\(pick.category))"
        if !Taste.shared.lovedPicks.contains(entry) { Taste.shared.lovedPicks.append(entry) }
    }

    func skip(_ pick: Pick) {
        Taste.shared.skippedPicks.append("\(pick.title) (\(pick.category))")
        batch?.picks.removeAll { $0.id == pick.id }
        save()
        writeSnapshot()
    }

    // MARK: Background and notifications

    /// Asks iOS to wake Stroll on Thursday morning to do the search.
    nonisolated static func scheduleBackgroundSearch() {
        let request = BGProcessingTaskRequest(identifier: taskID)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = nextSearchTime(after: .now)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskID)
        try? BGTaskScheduler.shared.submit(request)
    }

    nonisolated static func registerBackgroundSearch() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            let work = Task { @MainActor in
                await WeekendPicks.shared.refreshIfDue()
                WeekendPicks.scheduleBackgroundSearch()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = {
                work.cancel()
                WeekendPicks.scheduleBackgroundSearch()
            }
        }
    }

    private static func reminderContent() -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "This weekend"
        content.body = "Open Stroll to see things to do this weekend."
        content.userInfo = ["open": "weekend"]
        return content
    }

    /// A Thursday 6pm reminder, in case iOS didn't get round to the search in the background.
    /// Set for this week's Thursday if the search isn't done yet, otherwise next week's.
    func armReminder() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["weekend-thursday"])
        let c = Self.newYork
        var when = c.date(bySettingHour: 18, minute: 0, second: 0, of: Self.thursday(for: .now))!
        if when <= .now || batch?.week == Self.weekKey(for: .now) {
            when = c.date(byAdding: .day, value: 7, to: when)!
        }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when)
        try? await center.add(UNNotificationRequest(identifier: "weekend-thursday", content: Self.reminderContent(),
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }

    static func announce(count: Int) async {
        let content = UNMutableNotificationContent()
        content.title = "This weekend"
        content.body = "\(count) things to do this weekend, picked for you."
        content.sound = .default
        content.userInfo = ["open": "weekend"]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "weekend-ready", content: content, trigger: nil))
        await shared.armReminder()
    }

    // MARK: Saving

    private static var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("weekend.json")
    }

    private func save() {
        guard !Demo.isOn, !SelfTest.isRequested, let batch else { return }
        if let data = try? JSONEncoder().encode(batch) { try? data.write(to: Self.fileURL, options: .atomic) }
    }

    func writeSnapshot() {
        guard !SelfTest.isRequested else { return }
        var snapshot = WidgetSnapshot.load()
        snapshot.picks = (batch?.picks ?? []).prefix(6).map {
            .init(id: $0.id, title: $0.title, when: $0.when, venue: $0.venue, symbol: $0.symbol)
        }
        snapshot.weekendLabel = batch?.weekendLabel ?? ""
        snapshot.updated = .now
        snapshot.save()
        WidgetRefresh.reload()
    }
}
