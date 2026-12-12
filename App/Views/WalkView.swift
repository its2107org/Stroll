import Combine
import MapKit
import SwiftUI

struct WalkView: View {
    @State private var planner = Planner.shared
    @State private var router = Router.shared
    @State private var search = PlaceSearch()
    @FocusState private var searching: Bool

    var body: some View {
        List {
            Section {
                SearchField(text: $search.text, prompt: "Add a shop, café or address", focused: $searching)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
            }
            if searching || !search.text.isEmpty {
                results
            } else if planner.stops.isEmpty {
                empty
            } else {
                summary
                stops
                alongTheWay
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .environment(\.defaultMinListRowHeight, 10)
        .onChange(of: searching) { _, on in
            if on { router.detent = .large }
        }
        .onChange(of: search.text) { search.update(near: LocationModel.shared.best) }
    }

    // MARK: Search results

    @ViewBuilder
    private var results: some View {
        Section {
            ForEach(search.results, id: \.self) { result in
                Button {
                    Task {
                        if let place = await search.place(for: result) {
                            planner.add(place)
                            search.text = ""
                            searching = false
                            router.detent = .medium
                        }
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.red, .red.opacity(0.15))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(result.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                            if !result.subtitle.isEmpty {
                                Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if search.results.isEmpty && !search.text.isEmpty {
                Text("No matches yet")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
        }
    }

    // MARK: Empty

    private var empty: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text("Add the places you want to visit. Stroll finds the quickest walking order and things you'd like on the way.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button {
                    router.show(.ask, detent: .large)
                } label: {
                    Label("Plan a walk with Ask", systemImage: "bubble.left.and.text.bubble.right.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: Summary

    private var summary: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    if let plan = planner.plan {
                        Text(Format.minutes(plan.minutes))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .contentTransition(.numericText())
                        Text(Format.distance(plan.metres))
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Planning…")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if planner.isPlanning { ProgressView() }
                }
                HStack(spacing: 8) {
                    Chip(title: planner.keepOrder ? "My order" : "Best order",
                         symbol: planner.keepOrder ? "hand.draw" : "wand.and.stars", on: !planner.keepOrder) {
                        planner.keepOrder.toggle()
                        planner.schedulePlan()
                    }
                    Chip(title: "Back to start", symbol: "arrow.uturn.backward", on: planner.returnToStart) {
                        planner.returnToStart.toggle()
                        planner.schedulePlan()
                    }
                    Spacer(minLength: 0)
                }
                Button {
                    planner.openNextInMaps()
                } label: {
                    Label("Start walking", systemImage: "figure.walk")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                if let problem = planner.problem {
                    Text(problem).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .listRowSeparator(.hidden)
            .animation(.snappy, value: planner.plan?.minutes)
        }
    }

    // MARK: Stops

    private var stops: some View {
        Section {
            StopRow(symbol: planner.start == nil ? "location.fill" : "flag.fill",
                    title: planner.startPlace.name,
                    subtitle: planner.start == nil ? "Start" : "Start · \(planner.startPlace.address)",
                    badge: nil)
                .contextMenu {
                    if planner.start != nil {
                        Button("Start from where I am", systemImage: "location") { planner.startFromCurrentLocation() }
                    }
                }
                .listRowSeparator(.hidden)
            ForEach(Array(planner.displayOrder.enumerated()), id: \.element.id) { index, stop in
                VStack(alignment: .leading, spacing: 0) {
                    LegConnector(leg: planner.leg(arrivingAt: stop))
                    StopRow(symbol: nil, title: stop.name,
                            subtitle: [stop.category, stop.address].filter { !$0.isEmpty }.joined(separator: " · "),
                            badge: index + 1)
                }
                .contentShape(Rectangle())
                .onTapGesture { router.fly(to: stop.coordinate) }
                .contextMenu {
                    Button("Start from here", systemImage: "flag") { planner.startHere(stop) }
                    Button("Directions in Maps", systemImage: "arrow.triangle.turn.up.right.diamond") {
                        stop.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
                    }
                    Button("Remove", systemImage: "trash", role: .destructive) { planner.remove(stop.id) }
                }
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) { planner.remove(stop.id) }
                }
                .listRowSeparator(.hidden)
            }
            .onMove { planner.move(from: $0, to: $1) }
            if planner.plan?.returnsToStart == true, let leg = planner.plan?.legs.last {
                VStack(alignment: .leading, spacing: 0) {
                    LegConnector(leg: leg)
                    StopRow(symbol: "arrow.uturn.backward", title: "Back to start", subtitle: "", badge: nil)
                }
                .listRowSeparator(.hidden)
            }
            Button(role: .destructive) {
                withAnimation { planner.clear() }
            } label: {
                Text("Clear walk").font(.subheadline)
            }
            .listRowSeparator(.hidden)
            .padding(.top, 4)
        } header: {
            Text("Route").sectionHeader()
        }
    }

    // MARK: Along the way

    @ViewBuilder
    private var alongTheWay: some View {
        if !planner.suggestions.isEmpty || planner.isFindingSuggestions {
            Section {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 10) {
                            if planner.suggestions.isEmpty {
                                ProgressView().frame(width: 60, height: 92)
                            }
                            ForEach(planner.suggestions) { s in
                                SuggestionCard(suggestion: s) {
                                    withAnimation { planner.add(s.place) }
                                }
                                .id(s.id.uuidString)
                            }
                        }
                        .padding(.horizontal, 16)
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .onReceive(NotificationCenter.default.publisher(for: .strollScrollToSuggestion)) { note in
                        guard let id = note.object as? String else { return }
                        withAnimation { proxy.scrollTo(id, anchor: .center) }
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .padding(.bottom, 8)
            } header: {
                Text("On the way").sectionHeader()
            }
        }
    }
}

// MARK: - Pieces

struct StopRow: View {
    var symbol: String?
    var title: String
    var subtitle: String
    var badge: Int?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let badge {
                    Circle().fill(Theme.accent)
                    Text("\(badge)").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.white)
                } else {
                    Circle().fill(Theme.accent.opacity(0.14))
                    Image(systemName: symbol ?? "mappin").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                }
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.medium)).lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }
}

/// The dotted line between two stops, with the walking time.
struct LegConnector: View {
    var leg: Leg?

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { _ in
                    Circle().fill(Theme.accent.opacity(0.45)).frame(width: 3.5, height: 3.5)
                }
            }
            .frame(width: 30)
            if let leg {
                Text("\(Format.minutes(leg.minutes)) walk · \(Format.distance(leg.metres))\(leg.estimated ? " (estimate)" : "")")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text(" ").font(.caption)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

struct SuggestionCard: View {
    var suggestion: Suggestion
    var add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: suggestion.kind.symbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(.orange))
                Text(suggestion.kind.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            Text(suggestion.place.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2, reservesSpace: true)
            HStack {
                Text("+\(Int(suggestion.detour.rounded())) min")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button(action: add) {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Add \(suggestion.place.name) to the walk")
            }
        }
        .padding(12)
        .frame(width: 168)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.background.secondary))
        .contextMenu {
            Button("Directions in Maps", systemImage: "arrow.triangle.turn.up.right.diamond") {
                suggestion.place.mapItem.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
            }
        }
    }
}

struct Chip: View {
    var title: String
    var symbol: String
    var on: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(on ? Theme.accent : .primary)
                .background(Capsule().fill(on ? Theme.accent.opacity(0.14) : Color.secondary.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .focused(focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty || focused.wrappedValue {
                Button {
                    text = ""
                    focused.wrappedValue = false
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel search")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
    }
}

extension Text {
    func sectionHeader() -> some View {
        self.font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}

// MARK: - Place search

/// Suggests places as Ian types, like the search box in Maps.
@MainActor
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    var text = ""
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.pointOfInterest, .address]
    }

    func update(near centre: CLLocationCoordinate2D) {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { results = []; completer.cancel(); return }
        completer.region = MKCoordinateRegion(center: centre, span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08))
        completer.queryFragment = query
    }

    func place(for completion: MKLocalSearchCompletion) async -> Place? {
        let request = MKLocalSearch.Request(completion: completion)
        request.region = completer.region
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        var place = Place(item: item)
        if place.address.isEmpty { place.address = completion.subtitle }
        return place
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        Task { @MainActor in self.results = Array(self.completer.results.prefix(12)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}
}
