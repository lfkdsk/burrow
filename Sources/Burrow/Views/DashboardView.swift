import SwiftUI

@MainActor final class HealthSnapshot: ObservableObject {
    @Published var version: String?
    @Published var reading: MoleCLI.Health?
    @Published var failure: String?
    @Published var loading = false

    func refresh() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let cli = try MoleCLI.installed()
            version = try await Task.detached { try cli.version() }.value
            reading = try await Task.detached { try cli.health() }.value
            failure = nil
        } catch {
            failure = error.localizedDescription
            reading = nil
        }
    }
}

struct HealthStrip: View {
    @EnvironmentObject private var health: HealthSnapshot

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "heart.text.square.fill").font(.title).foregroundStyle(.teal)
            VStack(alignment: .leading, spacing: 3) {
                Text("Mole 健康评分  \(health.reading?.healthScore.map { "\($0) / 100" } ?? "—")").font(.headline)
                Text(health.failure ?? health.reading?.healthScoreMsg ?? (health.loading ? "正在获取系统快照…" : "暂无评分"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            if let uptime = health.reading?.uptime { Text("运行 \(uptime)").font(.callout) }
            if let count = health.reading?.zombieCount { Text("僵尸进程 \(count)").font(.callout) }
            Button { Task { await health.refresh() } } label: {
                Image(systemName: "arrow.clockwise")
            }.disabled(health.loading).help("刷新 Mole 快照")
        }.bentoCard()
    }
}

struct DashboardView: View {
    @Binding var selection: Module?
    @EnvironmentObject private var monitor: StatusMonitor
    @EnvironmentObject private var clean: CleanEngine
    @ObservedObject private var log = OperationLog.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("系统概览").font(.largeTitle.bold())
                    Spacer()
                    Text(Host.current().localizedName ?? "Mac").foregroundStyle(.secondary)
                }
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("启动磁盘 · 可用空间", systemImage: "internaldrive").opacity(0.85)
                        Text(monitor.diskTotal > 0 ? monitor.diskFree.humanSize : "—")
                            .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        ProgressView(value: Double(max(0, monitor.diskTotal - monitor.diskFree)), total: Double(max(1, monitor.diskTotal))).tint(.mint)
                        Text("总容量 \(monitor.diskTotal.humanSize)").font(.caption)
                    }
                    PlanetView(planet: .home, size: 138, glowing: true, showsBadge: false)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("预计可清理").opacity(0.85)
                        Text(clean.phase == .ready ? clean.totalSelectedSize.humanSize : "—")
                            .font(.title.bold()).contentTransition(.numericText())
                        switch clean.phase {
                        case .idle: Button("扫描可清理空间") { clean.scan() }
                        case .scanning(let detail): Text(detail).font(.caption).lineLimit(2)
                        case .ready: Button("查看 \(clean.totalSelectedCount) 项选择") { selection = .clean }
                        case .cleaning: Text("正在清理…")
                        }
                    }.frame(width: 165, alignment: .leading)
                }
                .buttonStyle(.borderedProminent).tint(.indigo).foregroundStyle(.white)
                .padding(.horizontal, 26).padding(.vertical, 18)
                .background(LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.31), Color(red: 0.14, green: 0.30, blue: 0.43)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 24))
                HealthStrip()
                HStack(spacing: 12) {
                    shortcut(.slim, "检查 Intel 代码")
                    shortcut(.analyze, "查找大文件")
                    shortcut(.status, "CPU \(monitor.cpuUsage.percentText) · 内存 \((Double(monitor.memUsed) / Double(max(1, monitor.memTotal))).percentText)")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("最近操作").font(.headline)
                    if log.records.isEmpty { Text("完成清理或卸载后，记录会显示在这里。").foregroundStyle(.secondary) }
                    ForEach(log.records.prefix(4)) { record in
                        HStack {
                            Text(record.date, format: .dateTime.month().day().hour().minute()).foregroundStyle(.secondary)
                            Text(record.detail).lineLimit(1)
                            Spacer()
                            Text(record.freedBytes.humanSize).monospacedDigit()
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).bentoCard()
            }.padding(24)
        }
    }

    private func shortcut(_ module: Module, _ detail: String) -> some View {
        Button { selection = module } label: {
            HStack {
                PlanetView(planet: module, size: 40)
                VStack(alignment: .leading, spacing: 5) {
                    Text(module.title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }.bentoCard().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
