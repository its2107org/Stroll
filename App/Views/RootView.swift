import MapKit
import SwiftUI

struct RootView: View {
    @State private var router = Router.shared
    @State private var planner = Planner.shared
    @State private var location = LocationModel.shared
    @State private var picks = WeekendPicks.shared
    @State private var camera: MapCameraPosition = .userLocation(fallback: .region(RootView.lenoxHill))
    @State private var visible = RootView.lenoxHill
    @State private var cameraDistance: Double = 2000
    @State private var selection: String?

    static let lenoxHill = MKCoordinateRegion(center: LocationModel.fallback,
                                              span: MKCoordinateSpan(latitudeDelta: 0.018, longitudeDelta: 0.018))

    var body: some View {
        GeometryReader { geo in
            map
                .safeAreaPadding(.bottom, panelHeight(in: geo.size.height))
        }
        .sheet(isPresented: .constant(true)) {
            PanelView()
                .presentationDetents([Router.small, .medium, .large], selection: $router.detent)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
                .presentationContentInteraction(.scrolls)
        }
        .onChange(of: planner.planRevision) { frameWalk() }
        .onChange(of: router.focus) { _, point in
            guard let point else { return }
            withAnimation(.smooth) {
                camera = .camera(MapCamera(centerCoordinate: point.coordinate, distance: 900))
            }
        }
        .onChange(of: router.section) { _, section in
            if section == .walk, planner.plan != nil { frameWalk() }
            if section == .subway, router.selectedStationID == nil {
                withAnimation(.smooth) { camera = .userLocation(fallback: .region(Self.lenoxHill)) }
            }
            if section == .weekend { frameWeekend() }
        }
        .onChange(of: selection) { _, value in handleSelection(value) }
        .onAppear { if Demo.isOn { frameWalk() } }
    }

    private func panelHeight(in height: CGFloat) -> CGFloat {
        router.detent == .medium ? height * 0.5 : 200
    }

    // MARK: Map

    private var map: some View {
        Map(position: $camera, selection: $selection) {
            UserAnnotation()

            if router.section == .walk || router.section == .ask {
                walkContent
            }
            if router.section == .weekend {
                ForEach(picks.batch?.picks ?? []) { pick in
                    if let c = pick.coordinate {
                        Marker(pick.title, systemImage: pick.symbol, coordinate: c)
                            .tint(.orange)
                            .tag("pick-\(pick.id)")
                    }
                }
            }
            if cameraDistance < 4500 || router.section == .subway {
                ForEach(visibleStations) { station in
                    Annotation(station.name, coordinate: station.coordinate, anchor: .center) {
                        StationPin(station: station, selected: router.selectedStationID == station.id)
                    }
                    .annotationTitles(cameraDistance < 1800 || router.section == .subway ? .automatic : .hidden)
                    .tag("station-\(station.id)")
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            visible = context.region
            cameraDistance = context.camera.distance
        }
    }

    @MapContentBuilder
    private var walkContent: some MapContent {
        if let plan = planner.plan {
            ForEach(plan.legs) { leg in
                if let line = leg.polyline {
                    MapPolyline(line)
                        .stroke(Theme.accent.opacity(0.25), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                    MapPolyline(line)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round,
                                                                 dash: leg.estimated ? [2, 9] : []))
                }
            }
        }
        if let start = planner.start {
            Annotation(start.name, coordinate: start.coordinate, anchor: .center) {
                Circle().fill(.white).frame(width: 18, height: 18)
                    .overlay(Circle().fill(Theme.accent).padding(4))
                    .shadow(radius: 2)
            }
        }
        ForEach(Array(planner.displayOrder.enumerated()), id: \.element.id) { index, stop in
            Annotation(stop.name, coordinate: stop.coordinate, anchor: .bottom) {
                StopPin(number: index + 1)
            }
            .tag("stop-\(stop.id.uuidString)")
        }
        ForEach(planner.suggestions) { s in
            Annotation(s.place.name, coordinate: s.place.coordinate, anchor: .center) {
                Image(systemName: s.kind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.orange))
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .shadow(radius: 1.5)
            }
            .annotationTitles(cameraDistance < 1500 ? .automatic : .hidden)
            .tag("suggestion-\(s.id.uuidString)")
        }
    }

    private var visibleStations: [Station] {
        let r = visible
        let latPad = r.span.latitudeDelta * 0.6, lonPad = r.span.longitudeDelta * 0.6
        let list = Subway.stations.filter {
            abs($0.lat - r.center.latitude) < latPad && abs($0.lon - r.center.longitude) < lonPad
        }
        return Array(list.prefix(80))
    }

    // MARK: Camera

    private func frameWalk() {
        guard let plan = planner.plan else { return }
        var rect = plan.legs.compactMap(\.polyline).reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
        for p in [plan.start] + plan.order { rect = rect.union(MKMapRect(origin: MKMapPoint(p.coordinate), size: .init(width: 1, height: 1))) }
        guard !rect.isNull else { return }
        let pad = max(rect.width, rect.height) * 0.18 + 300
        withAnimation(.smooth(duration: 0.6)) { camera = .rect(rect.insetBy(dx: -pad, dy: -pad)) }
    }

    private func frameWeekend() {
        let coords = (picks.batch?.picks ?? []).compactMap(\.coordinate)
        guard !coords.isEmpty else { return }
        var rect = MKMapRect.null
        for c in coords + [location.best] { rect = rect.union(MKMapRect(origin: MKMapPoint(c), size: .init(width: 1, height: 1))) }
        let pad = max(rect.width, rect.height) * 0.15 + 400
        withAnimation(.smooth(duration: 0.6)) { camera = .rect(rect.insetBy(dx: -pad, dy: -pad)) }
    }

    private func handleSelection(_ value: String?) {
        guard let tag = value else { return }
        if tag.hasPrefix("station-") {
            router.selectedStationID = String(tag.dropFirst("station-".count))
            router.show(.subway)
        } else if tag.hasPrefix("suggestion-") {
            router.show(.walk)
            NotificationCenter.default.post(name: .strollScrollToSuggestion, object: String(tag.dropFirst("suggestion-".count)))
        } else if tag.hasPrefix("pick-") {
            router.show(.weekend)
            router.sheet = .pick(String(tag.dropFirst("pick-".count)))
        }
        selection = nil
    }
}

extension Notification.Name {
    static let strollScrollToSuggestion = Notification.Name("strollScrollToSuggestion")
}

struct StopPin: View {
    var number: Int

    var body: some View {
        VStack(spacing: 0) {
            Text("\(number)")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.accent))
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
            Triangle().fill(Theme.accent).frame(width: 10, height: 7).offset(y: -1)
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: .init(x: rect.minX, y: rect.minY))
            p.addLine(to: .init(x: rect.maxX, y: rect.minY))
            p.addLine(to: .init(x: rect.midX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

struct StationPin: View {
    var station: Station
    var selected: Bool

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(station.routes.prefix(selected ? 8 : 4), id: \.self) { route in
                RouteBullet(route: route, size: selected ? 18 : 13)
            }
        }
        .padding(2.5)
        .background(Capsule().fill(.background))
        .overlay(Capsule().stroke(selected ? Color.primary : .secondary.opacity(0.4), lineWidth: selected ? 1.5 : 0.5))
        .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
    }
}
