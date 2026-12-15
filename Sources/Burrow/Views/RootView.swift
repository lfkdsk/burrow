import SwiftUI

struct RootView: View {
    @State private var selection: Module? = .home
    @StateObject private var clean = CleanEngine()
    @StateObject private var health = HealthSnapshot()
    @StateObject private var optimize = OptimizeEngine()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                row(.home)
                Section("空间管理") { row(.clean); row(.purge); row(.installer); row(.analyze) }
                Section("应用与系统") { row(.software); row(.slim); row(.optimize); row(.status) }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 176, ideal: 200, max: 240)
            .safeAreaInset(edge: .bottom) {
                SettingsLink { Label(health.version.map { "Mole \($0)" } ?? "设置", systemImage: "gearshape") }
                    .buttonStyle(.plain).font(.callout).padding(14)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "circle.grid.cross.fill")
                        .foregroundStyle(
                            LinearGradient(colors: Module.clean.planetColors,
                                           startPoint: .top, endPoint: .bottom)
                        )
                    Text("Burrow").font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        } detail: {
            Group {
                switch selection ?? .home {
                case .home: DashboardView(selection: $selection)
                case .slim: SlimView()
                case .clean: CleanView()
                case .purge: PurgeView()
                case .installer: InstallerView()
                case .software: SoftwareView()
                case .optimize: OptimizeView()
                case .analyze: AnalyzeView()
                case .status: StatusView()
                }
            }
            .environmentObject(clean)
            .environmentObject(health)
            .environmentObject(optimize)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: selection)
            .background(SpaceBackground())
        }
        .task { await health.refresh() }
    }

    private func row(_ module: Module) -> some View {
        HStack(spacing: 10) {
            if module == .home {
                Image(systemName: "circle.hexagongrid.fill").font(.title2).frame(width: 30)
            } else {
                PlanetView(planet: module, size: 30, glowing: selection == module)
            }
            Text(module.title).fontWeight(selection == module ? .semibold : .regular)
            Spacer()
            if module == .slim { Text("CLI").font(.caption2.bold()).opacity(0.7) }
        }
        .padding(.vertical, 3).tag(module)
    }
}

/// 深空渐变背景
struct SpaceBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if scheme == .dark {
                LinearGradient(colors: [Color(red: 0.06, green: 0.07, blue: 0.11),
                                        Color(red: 0.09, green: 0.09, blue: 0.15)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                Color(nsColor: .windowBackgroundColor)
            }
        }
        .ignoresSafeArea()
    }
}
