import SwiftUI

@main
struct PvsWatchMacApp: App {
    @State private var store = Store()

    var body: some Scene {
        WindowGroup("PVS Watch") {
            MacRoot()
                .environment(store)
                .preferredColorScheme(.dark)
                .tint(Theme.tint)
                .frame(minWidth: 760, minHeight: 520)
                .task { store.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Refresh") { Task { await store.refreshAll() } }.keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView()
                .environment(store)
                .preferredColorScheme(.dark)
                .frame(width: 520, height: 640)
        }
    }
}

// The window: one bare black surface. No sidebar: the sections are a
// floating pill in the header, so the content gets the whole window.
struct MacRoot: View {
    @Environment(Store.self) private var store
    @SceneStorage("section") private var section: AppSection = .now

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch section {
                case .now: NowView()
                case .battery: BatteryView()
                case .history: HistoryView()
                case .money: MoneyView()
                case .outages: OutagesView()
                case .panels: PanelsView()
                case .system: SystemView()
                case .settings: SettingsView()
                }
            }
            .id(section)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.openSection) { section = $0 }
        .background(Theme.bg)
        .ignoresSafeArea()
        // `-section <name>` launch argument (development) opens a section.
        // (After the scene's saved section is restored, so it wins.)
        .task {
            guard let s = AppSection(rawValue: UserDefaults.standard.string(forKey: "section") ?? "") else { return }
            try? await Task.sleep(for: .milliseconds(300))
            section = s
        }
    }

    private var header: some View {
        ZStack {
            NavPill(section: $section)
            HStack(spacing: 10) {
                Spacer()
                if let e = store.error {
                    Image(systemName: "wifi.exclamationmark").font(.caption).foregroundStyle(Theme.red).help(e)
                        .accessibilityLabel(e)
                } else if let t = store.lastOK {
                    Text(t.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(Theme.dim)
                        .help("Last updated").accessibilityLabel("Updated \(t.formatted(date: .omitted, time: .shortened))")
                }
                Button { Task { await store.refreshAll() } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.text)
                        .frame(width: 30, height: 30).background(Theme.card, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).help("Refresh (⌘R)").accessibilityLabel("Refresh")
            }
        }
        .padding(.horizontal, 18).frame(height: 58)
    }
}

// The sections as one floating capsule: icons, with the name spelled out
// for the one you are on.
struct NavPill: View {
    @Binding var section: AppSection
    @State private var hover: AppSection?
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppSection.allCases) { s in
                let on = section == s
                Button { withAnimation(.snappy(duration: 0.28)) { section = s } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: s.icon).font(.system(size: 13, weight: .medium))
                        if on { Text(s.title).font(.system(size: 13, weight: .semibold)).fixedSize() }
                    }
                    .foregroundStyle(on ? Theme.text : hover == s ? Theme.text.opacity(0.85) : Theme.dim)
                    .padding(.horizontal, on ? 14 : 11).frame(height: 30)
                    .background {
                        if on { Capsule().fill(Color.white.opacity(0.13)).matchedGeometryEffect(id: "on", in: ns) }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hover = $0 ? s : (hover == s ? nil : hover) }
                .help(s.title).accessibilityLabel(s.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}
