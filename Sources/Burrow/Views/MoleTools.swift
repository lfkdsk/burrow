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
        case slim = "slim"
        case touchID = "touchid"
        case whitelist = "optimize --whitelist"
        case paths = "purge --paths"
        case uninstall = "uninstall --dry-run"
        case purge = "purge --dry-run"
        case installer = "installer --dry-run"

        var title: String {
            switch self {
            case .slim: return "选择应用并瘦身"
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

struct SlimView: View {
    @State private var preview = false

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
            if preview {
                PreviewOutput(command: .slim)
                HStack {
                    Text("在终端逐项选择，确认后才会替换应用。").foregroundStyle(.secondary)
                    Spacer()
                    TerminalAction(command: .slim).buttonStyle(.borderedProminent)
                }
            } else {
                Button("检查可瘦身应用") { preview = true }.buttonStyle(.borderedProminent).controlSize(.large)
                Spacer()
            }
        }.padding(22)
    }
}
