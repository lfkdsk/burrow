import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            WhitelistSettings()
                .tabItem { Label("白名单", systemImage: "checkmark.shield") }
            HistorySettings()
                .tabItem { Label("历史", systemImage: "clock.arrow.circlepath") }
            MoleSettings()
                .tabItem { Label("Mole CLI", systemImage: "terminal") }
            AboutSettings()
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .frame(width: 480, height: 380)
    }
}

private struct MoleSettings: View {
    @State private var cli: MoleCLI?
    @State private var version = ""
    @State private var sessions: [MoleCLI.History.Session] = []
    @State private var message = ""
    @State private var busy = false
    @State private var confirmUpdate = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Mole \(version)").font(.headline)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("刷新") { load() }
                Button("更新 CLI…") { confirmUpdate = true }.disabled(cli == nil)
            }
            .disabled(busy)
            if let cli {
                Text(cli.executable.path).font(.caption).foregroundStyle(.secondary)
            }
            if !message.isEmpty {
                ScrollView { Text(message).textSelection(.enabled) }.frame(maxHeight: 70)
            }
            Text("最近 20 次 CLI 操作 · 不计入 Burrow 释放量").font(.caption)
            List(sessions.indices, id: \.self) { index in
                let session = sessions[index]
                VStack(alignment: .leading) {
                    HStack {
                        Text("mo \(session.command)").font(.body.monospaced())
                        Spacer()
                        if session.attribution == "ambiguous" {
                            Text("旧记录归属不确定")
                        } else {
                            Text("\(session.items) 项 · \(session.size)")
                        }
                    }
                    HStack {
                        Text(session.startedAt)
                        if session.endedAt?.isEmpty != false { Text("无结束记录") }
                        if let failed = session.failedTasks, failed > 0 { Text("失败 \(failed) 项") }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if !busy && sessions.isEmpty && cli != nil && message.isEmpty { Text("暂无 CLI 历史") }
            }
        }
        .padding(16)
        .onAppear { load() }
        .alert("更新 Mole CLI？", isPresented: $confirmUpdate) {
            Button("取消", role: .cancel) {}
            Button("更新") { if let cli { load(updating: cli) } }
        } message: {
            Text("将执行 \(cli?.executable.path ?? "mole") update 更新本机安装。如需管理员权限，请在终端执行 mo update。")
        }
    }

    @MainActor private func load(updating target: MoleCLI? = nil) {
        guard !busy else { return }
        busy = true
        message = target == nil ? "" : "正在更新 Mole…"
        sessions = []
        cli = nil
        version = ""
        Task {
            defer { busy = false }
            do {
                let installed = try target ?? MoleCLI.installed()
                let detected = try await Task.detached {
                    try target?.update()
                    return try installed.version()
                }.value
                cli = installed
                version = detected
                sessions = try await Task.detached { try installed.history().sessions }.value
                if target != nil { message = "更新命令已完成，当前版本 \(detected)。" }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

private struct HistorySettings: View {
    @ObservedObject private var log = OperationLog.shared

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("累计释放 \(log.totalFreed.humanSize) · 共 \(log.records.count) 条记录")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                if !log.records.isEmpty {
                    Button("清空历史") { log.clear() }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            if log.records.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    Text("暂无操作记录\n清理 / 卸载等操作会自动记录在这里")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                Spacer()
            } else {
                List(log.records) { rec in
                    HStack(spacing: 10) {
                        Text(rec.module)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rec.detail).font(.callout).lineLimit(1)
                            Text(Self.dateFormatter.string(from: rec.date))
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Text(rec.freedBytes.humanSize)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
    }
}

private struct WhitelistSettings: View {
    @EnvironmentObject var whitelist: WhitelistStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("白名单中的路径不会出现在清理扫描结果里。")
                .font(.callout)
                .foregroundStyle(.secondary)
            if whitelist.paths.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    Text("暂无白名单条目\n在清理结果中右键任意条目即可加入")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                Spacer()
            } else {
                List {
                    ForEach(Array(whitelist.paths).sorted(), id: \.self) { path in
                        HStack {
                            Text(path)
                                .font(.callout)
                                .truncationMode(.middle)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                whitelist.remove(path)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(16)
    }
}

private struct AboutSettings: View {
    @EnvironmentObject var updater: UpdaterViewModel

    /// 从 App 包读取真实版本号,避免硬编码与实际发布版本脱节。
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String
        if let build, !build.isEmpty {
            return "v\(short) (\(build))"
        }
        return "v\(short)"
    }

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            PlanetView(planet: .home, size: 72, showsBadge: false)
            Text("Burrow").font(.title.bold())
            Text(versionText).font(.caption).foregroundStyle(.secondary)
            Text("Mac 系统维护工具\n清理 · 工程 · 安装包 · 软件 · 优化 · 分析 · 状态")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            VStack(spacing: 8) {
                Button {
                    updater.checkForUpdates()
                } label: {
                    Label("检查更新", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(!updater.canCheckForUpdates)

                Toggle("自动检查更新", isOn: Binding(
                    get: { updater.automaticallyChecksForUpdates },
                    set: { updater.automaticallyChecksForUpdates = $0 }
                ))
                .toggleStyle(.checkbox)
                .font(.callout)
            }
            .padding(.top, 4)

            Text("灵感来自开源项目 Mole")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(16)
    }
}
