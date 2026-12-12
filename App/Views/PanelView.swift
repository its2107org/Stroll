import SwiftUI

/// The pull-up panel over the map, with the four parts of the app.
struct PanelView: View {
    @State private var router = Router.shared

    var body: some View {
        NavigationStack {
            Group {
                switch router.section {
                case .walk: WalkView()
                case .subway: SubwayView()
                case .weekend: WeekendView()
                case .ask: AskView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text(router.section.title)
                        .font(.title2.bold())
                        .fixedSize()
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.sheet = .settings } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SectionBar()
            }
        }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .settings: SettingsView()
            case .pick(let id): PickDetail(id: id)
            }
        }
    }
}

/// The row of four buttons along the bottom of the panel.
struct SectionBar: View {
    @State private var router = Router.shared

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Router.Section.allCases) { section in
                let on = router.section == section
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        router.show(section, detent: section == .ask ? .large : nil)
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(height: 22)
                        Text(section.title)
                            .font(.caption2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .foregroundStyle(on ? Theme.accent : .secondary)
                    .background {
                        if on { Capsule().fill(Theme.accent.opacity(0.13)) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(5)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .sensoryFeedback(.selection, trigger: router.section)
    }
}
