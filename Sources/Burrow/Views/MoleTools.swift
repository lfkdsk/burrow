import SwiftUI

struct PreviewButton: View {
    let command: MoleCLI.Preview
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Label(command == .touchid ? "Touch ID 状态" : "Mole 预览", systemImage: "terminal")
        }
        .sheet(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Mole CLI").font(.title2.bold())
                    Spacer()
                    Button("关闭") { showing = false }.keyboardShortcut(.cancelAction)
                }
                PreviewOutput(command: command)
            }.padding(20).frame(width: 710, height: 480)
        }
    }
}

struct PreviewOutput: View {
    let command: MoleCLI.Preview
    @State private var output = ""
    @State private var running = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("mo " + command.arguments.joined(separator: " ")).font(.body.monospaced())
                Spacer()
                if running { ProgressView().controlSize(.small) }
                Button("重新检查") { Task { await check() } }.disabled(running)
            }
            Text("只读检查 · 使用 Mole 自己的范围和规则，结果不会自动勾选或执行。")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(output).font(.callout.monospaced()).textSelection(.enabled)
                    .foregroundStyle(failed ? Color.orange : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).bentoCard()
        }.task { await check() }
    }

    @MainActor private func check() async {
        guard !running else { return }
        running = true
        failed = false
        output = "正在检查…"
        defer { running = false }
        do {
            let text = try await Task.detached { [command] in try MoleCLI.installed().preview(command) }.value
            output = text.isEmpty ? "命令已完成，未返回内容。" : text
        } catch {
            failed = true
            output = error.localizedDescription
        }
    }
}

struct TerminalAction: View {
    enum Command: String {
        case touchID = "touchid"
        case whitelist = "optimize --whitelist"
        case paths = "purge --paths"
        case uninstall = "uninstall --dry-run"
        case purge = "purge --dry-run"
        case installer = "installer --dry-run"

        var title: String {
            switch self {
            case .touchID: return "配置 Touch ID"
            case .whitelist: return "优化白名单"
            case .paths: return "Mole 扫描目录"
            case .uninstall, .purge, .installer: return "Mole 预览"
            }
        }
    }

    let command: Command
    @State private var confirm = false
    @State private var failure: String?

    var body: some View {
        Button(command.title + "…") { confirm = true }
            .confirmationDialog("在终端中运行 mo \(command.rawValue)？", isPresented: $confirm, titleVisibility: .visible) {
                Button("打开终端") { launch() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("请在 Mole 的交互界面中核对选项后确认。更改仅适用于 Mole，Burrow 的原生规则独立管理。")
            }
            .alert("无法打开终端", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("好") { failure = nil }
            } message: { Text(failure ?? "") }
    }

    private func launch() {
        do {
            let cli = try MoleCLI.installed()
            let directory = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                                         appropriateFor: FileManager.default.temporaryDirectory, create: true)
            let file = directory.appendingPathComponent("Burrow.command")
            let path = cli.executable.path.replacingOccurrences(of: "'", with: "'\\''")
            let script = "#!/bin/bash\n/bin/rm -f -- \"$0\"\nexec '\(path)' \(command.rawValue)\n"
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            guard NSWorkspace.shared.open(file) else {
                try? FileManager.default.removeItem(at: file)
                failure = "请在终端运行 mo \(command.rawValue)"
                return
            }
        } catch { failure = error.localizedDescription }
    }
}

@MainActor final class SlimEngine: ObservableObject {
    @Published var apps: [SlimCandidate] = []
    @Published var selection = Set<String>()
    @Published var results = [String: String]()
    @Published var activity: String?
    @Published var message = "检查 Apple Silicon 上可移除的 Intel 代码。"

    var selected: [SlimCandidate] { apps.filter { selection.contains($0.path) } }

    func scan() async {
        guard activity == nil else { return }
        activity = "正在检查通用应用和签名…"
        defer { activity = nil }
        apps = []
        selection = []
        results = [:]
        do {
            apps = try await Task.detached { try MoleCLI.installed().scanSlim() }.value
            message = apps.isEmpty ? "没有符合条件的应用" : "\(apps.count) 个应用 · 共 \(apps.reduce(Int64(0)) { $0 + $1.bytes }.humanSize)"
        } catch { message = error.localizedDescription }
    }

    func apply(_ confirmed: [SlimCandidate]) async {
        guard activity == nil, !confirmed.isEmpty, confirmed == selected else { return }
        activity = "正在复核并处理 \(confirmed.count) 个应用，请勿打开目标应用…"
        defer { activity = nil }
        apps = confirmed
        selection = []
        do {
            results = try await Task.detached { try MoleCLI.installed().slim(confirmed) }.value
            let done = confirmed.filter { results[$0.path] == "已瘦身" }
            message = "完成 \(done.count) / \(confirmed.count) · 预计减少 \(done.reduce(Int64(0)) { $0 + $1.bytes }.humanSize) · 原件保留在废纸篓"
        } catch {
            apps = []
            message = error.localizedDescription
        }
    }
}

struct SlimView: View {
    @EnvironmentObject private var engine: SlimEngine
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ModuleHeader(module: .slim)
            HStack(spacing: 18) {
                PlanetView(planet: .slim, size: 88, glowing: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("保留 Apple Silicon 代码").font(.title2.bold())
                    Text("Mole 在副本上处理兼容应用，校验通过后将原件移到废纸篓。应用升级后 Intel 代码可能恢复。")
                    Text("请先退出目标应用。依赖 Rosetta 的应用应保留 Intel 代码。")
                        .foregroundStyle(.orange)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.bentoCard()
            if engine.apps.isEmpty {
                Spacer()
                VStack(spacing: 14) {
                    if engine.activity != nil { ProgressView() }
                    Text(engine.activity ?? engine.message).multilineTextAlignment(.center)
                    Button("检查可瘦身应用") { Task { await engine.scan() } }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(engine.activity != nil)
                    Text("仅扫描，不会自动替换应用").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
                Spacer()
            } else {
                candidates
            }
        }.padding(22)
    }

    @ViewBuilder private var candidates: some View {
        HStack {
            if engine.activity != nil { ProgressView().controlSize(.small) }
            Text(engine.activity ?? engine.message).font(.headline)
            Spacer()
            Button("重新扫描") { Task { await engine.scan() } }
                .disabled(engine.activity != nil)
        }
        List(engine.apps) { app in
            HStack {
                if engine.results.isEmpty {
                    Toggle(app.name, isOn: Binding(get: { engine.selection.contains(app.path) }, set: { chosen in
                        if chosen { engine.selection.insert(app.path) } else { engine.selection.remove(app.path) }
                    })).labelsHidden().toggleStyle(.checkbox).disabled(engine.activity != nil)
                }
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading) {
                    Text(app.name).font(.headline)
                    Text(app.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(app.path)
                }
                Spacer()
                if let result = engine.results[app.path] {
                    Text(result).foregroundStyle(result == "已瘦身" ? Color.green : .orange).textSelection(.enabled)
                }
                Text(app.bytes.humanSize).monospacedDigit()
            }.padding(.vertical, 4)
        }.clipShape(RoundedRectangle(cornerRadius: 12))
        if engine.results.isEmpty && engine.activity == nil {
            let chosen = engine.selected
            let size = chosen.reduce(Int64(0)) { $0 + $1.bytes }.humanSize
            HStack {
                Text("已选 \(chosen.count) 个应用 · 预计减少 \(size)")
                Spacer()
                Button("瘦身所选应用…") { confirming = true }.buttonStyle(.borderedProminent)
                    .disabled(chosen.isEmpty || engine.activity != nil)
            }.sheet(isPresented: $confirming) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("确认替换 \(chosen.count) 个应用？").font(.title2.bold())
                    Text("预计减少 \(size)。请先退出这些应用。Mole 会验证副本签名与 Gatekeeper，原件移入废纸篓，清空后才会释放空间。")
                    List(chosen) { Text($0.path).textSelection(.enabled) }
                    HStack {
                        Spacer()
                        Button("取消") { confirming = false }.keyboardShortcut(.cancelAction)
                        Button("确认瘦身", role: .destructive) {
                            confirming = false
                            Task { await engine.apply(chosen) }
                        }
                    }
                }.padding(20).frame(width: 520, height: 340)
            }
        }
    }
}
