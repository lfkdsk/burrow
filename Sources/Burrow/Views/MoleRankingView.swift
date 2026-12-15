import SwiftUI

struct MoleRankingView: View {
    let start: URL
    @State private var path: URL?
    @State private var result: MoleCLI.Analysis?
    @State private var failure: String?
    @State private var running = false
    @State private var filesOnly = true

    private var current: URL { path ?? start }

    private var rows: [MoleCLI.Analysis.Entry] {
        guard let result else { return [] }
        let entries = filesOnly ? (result.largeFiles ?? result.entries.filter { $0.isDir == false }) : result.entries
        return entries.sorted { $0.size > $1.size }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { scan(current.deletingLastPathComponent()) } label: { Image(systemName: "arrow.up") }
                    .disabled(current.path == "/")
                Text(current.path).lineLimit(1).truncationMode(.middle).help(current.path)
                Spacer()
                Button("选择目录…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let directory = panel.url { scan(directory) }
                }
                Button("刷新") { scan(current) }
            }.disabled(running)
            if running {
                ProgressView("Mole 正在分析目录…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let failure {
                Text(failure).foregroundStyle(.orange).textSelection(.enabled)
            } else if let result {
                HStack {
                    Text(measured(result.totalSize, status: result.scanStatus)).font(.title2.bold())
                    Spacer()
                    Picker("显示", selection: $filesOnly) {
                        Text("大文件").tag(true)
                        Text("当前目录").tag(false)
                    }.pickerStyle(.segmented).frame(width: 240)
                }
                List(rows, id: \.path) { entry in
                    let url = URL(fileURLWithPath: entry.path)
                    Button {
                        if entry.isDir == true { scan(url) } else { DiskUtils.revealInFinder(url) }
                    } label: {
                        HStack {
                            Image(systemName: entry.isDir == true ? "folder.fill" : "doc").foregroundStyle(.teal)
                            VStack(alignment: .leading) {
                                Text(url.lastPathComponent).lineLimit(1)
                                Text(url.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Text(measured(entry.size, status: entry.scanStatus ?? (entry.isDir == true ? nil : "complete"))).monospacedDigit()
                            Image(systemName: entry.isDir == true ? "chevron.right" : "magnifyingglass")
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }.overlay { if rows.isEmpty { Text("Mole 未返回匹配项目").foregroundStyle(.secondary) } }
                Text("按占用从大到小排列 · 单击目录深入分析，单击文件在 Finder 中显示").font(.caption)
            }
            Spacer(minLength: 0)
        }.padding(20).onAppear { scan(start) }
    }

    private func measured(_ bytes: Int64, status: String?) -> String {
        switch status {
        case "complete": return bytes.humanSize
        case "partial": return "部分可读 ≥ \(bytes.humanSize)"
        case "unavailable": return "无法读取"
        default: return "\(bytes.humanSize) · 完整性未知"
        }
    }

    private func scan(_ directory: URL) {
        guard !running else { return }
        running = true
        path = directory
        failure = nil
        result = nil
        Task {
            defer { running = false }
            do {
                result = try await Task.detached { try MoleCLI.installed().analyze(directory) }.value
            } catch { failure = error.localizedDescription }
        }
    }
}
