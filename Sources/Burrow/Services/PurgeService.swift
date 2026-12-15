import Foundation

// MARK: - 规则

/// 一类可清理的工程产物目录:目录名 + 需在其父目录存在的「工程标记」文件。
/// markers 为空表示仅凭目录名即可判定(如 __pycache__)。
struct ArtifactRule {
    let dirName: String
    let markers: [String]
    let label: String
    let ecosystem: String
    /// 是否默认勾选;dist/build/vendor/venv 这类含义宽泛或重建代价高的默认不勾。
    var safeDefault: Bool = true
}

// MARK: - 模型

struct PurgeItem: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let projectName: String
    let label: String
    let ecosystem: String
    let size: Int64
    var isSelected: Bool
}

struct PurgeGroup: Identifiable {
    let ecosystem: String
    var items: [PurgeItem]
    var id: String { ecosystem }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedSize: Int64 { items.filter(\.isSelected).reduce(0) { $0 + $1.size } }
    var selectedCount: Int { items.filter(\.isSelected).count }
}

// MARK: - 引擎

final class PurgeEngine: ObservableObject {
    enum Phase: Equatable {
        case idle
        case scanning(String)
        case ready
        case cleaning
    }

    @Published var phase: Phase = .idle
    @Published var groups: [PurgeGroup] = []
    @Published var scannedCount = 0
    private(set) var scanRoots: [URL] = []
    @Published var report: CleanReport?

    private var scanTask: Task<Void, Never>?

    /// 已知的工程产物目录规则
    static let rules: [ArtifactRule] = [
        ArtifactRule(dirName: "node_modules", markers: ["package.json"], label: "node_modules", ecosystem: "Node.js"),
        ArtifactRule(dirName: ".next", markers: ["package.json"], label: ".next", ecosystem: "Next.js"),
        ArtifactRule(dirName: ".nuxt", markers: ["package.json"], label: ".nuxt", ecosystem: "Nuxt"),
        ArtifactRule(dirName: ".turbo", markers: ["package.json", "turbo.json"], label: ".turbo", ecosystem: "Turborepo"),
        ArtifactRule(dirName: "dist", markers: ["package.json"], label: "dist", ecosystem: "前端产物", safeDefault: false),
        ArtifactRule(dirName: ".build", markers: ["Package.swift"], label: ".build", ecosystem: "Swift"),
        ArtifactRule(dirName: "target", markers: ["Cargo.toml", "pom.xml", "build.sbt"], label: "target", ecosystem: "Rust / Maven"),
        ArtifactRule(dirName: "build", markers: ["build.gradle", "build.gradle.kts", "settings.gradle", "CMakeLists.txt", "pubspec.yaml"], label: "build", ecosystem: "Gradle / CMake", safeDefault: false),
        ArtifactRule(dirName: ".gradle", markers: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"], label: ".gradle", ecosystem: "Gradle"),
        ArtifactRule(dirName: "Pods", markers: ["Podfile"], label: "Pods", ecosystem: "CocoaPods"),
        ArtifactRule(dirName: "Carthage", markers: ["Cartfile"], label: "Carthage", ecosystem: "Carthage"),
        ArtifactRule(dirName: "vendor", markers: ["composer.json", "go.mod", "Gemfile"], label: "vendor", ecosystem: "PHP / Go / Ruby", safeDefault: false),
        ArtifactRule(dirName: ".venv", markers: ["requirements.txt", "pyproject.toml", "setup.py", "Pipfile"], label: ".venv", ecosystem: "Python venv", safeDefault: false),
        ArtifactRule(dirName: "venv", markers: ["requirements.txt", "pyproject.toml", "setup.py", "Pipfile"], label: "venv", ecosystem: "Python venv", safeDefault: false),
        ArtifactRule(dirName: "__pycache__", markers: [], label: "__pycache__", ecosystem: "Python 缓存"),
        ArtifactRule(dirName: ".pytest_cache", markers: [], label: ".pytest_cache", ecosystem: "Python 缓存"),
        ArtifactRule(dirName: ".mypy_cache", markers: [], label: ".mypy_cache", ecosystem: "Python 缓存"),
        ArtifactRule(dirName: ".ruff_cache", markers: [], label: ".ruff_cache", ecosystem: "Python 缓存"),
        ArtifactRule(dirName: ".terraform", markers: [".terraform.lock.hcl"], label: ".terraform", ecosystem: "Terraform"),
        ArtifactRule(dirName: ".terragrunt-cache", markers: ["terragrunt.hcl"], label: ".terragrunt-cache", ecosystem: "Terragrunt", safeDefault: false),
        ArtifactRule(dirName: ".tox", markers: ["tox.ini", "pyproject.toml", "setup.cfg"], label: ".tox", ecosystem: "Python venv", safeDefault: false),
        ArtifactRule(dirName: ".nox", markers: ["noxfile.py"], label: ".nox", ecosystem: "Python venv", safeDefault: false),
        ArtifactRule(dirName: ".output", markers: ["nuxt.config.ts", "nuxt.config.js"], label: ".output", ecosystem: "Nuxt", safeDefault: false),
        ArtifactRule(dirName: ".parcel-cache", markers: ["package.json"], label: ".parcel-cache", ecosystem: "Parcel", safeDefault: false),
        ArtifactRule(dirName: ".angular", markers: ["angular.json"], label: ".angular", ecosystem: "Angular", safeDefault: false),
        ArtifactRule(dirName: ".svelte-kit", markers: ["svelte.config.js", "svelte.config.ts"], label: ".svelte-kit", ecosystem: "SvelteKit", safeDefault: false),
        ArtifactRule(dirName: ".astro", markers: ["astro.config.mjs", "astro.config.ts", "astro.config.js"], label: ".astro", ecosystem: "Astro", safeDefault: false),
        ArtifactRule(dirName: ".expo", markers: ["app.json", "app.config.js", "app.config.ts"], label: ".expo", ecosystem: "Expo", safeDefault: false),
        ArtifactRule(dirName: ".dart_tool", markers: ["pubspec.yaml"], label: ".dart_tool", ecosystem: "Dart / Flutter", safeDefault: false),
        ArtifactRule(dirName: ".zig-cache", markers: ["build.zig"], label: ".zig-cache", ecosystem: "Zig", safeDefault: false),
        ArtifactRule(dirName: "zig-out", markers: ["build.zig"], label: "zig-out", ecosystem: "Zig", safeDefault: false),
        ArtifactRule(dirName: ".cxx", markers: ["build.gradle", "build.gradle.kts"], label: ".cxx", ecosystem: "Android NDK", safeDefault: false),
        ArtifactRule(dirName: "coverage", markers: ["package.json", "pyproject.toml", "jest.config.js"], label: "coverage", ecosystem: "测试覆盖率", safeDefault: false),
    ]

    /// 不进入递归的重目录(与工程无关,避免误扫和性能问题)
    private static let skipNames: Set<String> = [
        "Library", "Applications", ".Trash", "Pictures", "Music", "Movies",
        "Photos Library.photoslibrary", ".git", ".svn", ".hg", ".cache",
    ]

    var totalSelectedSize: Int64 { groups.reduce(0) { $0 + $1.selectedSize } }
    var totalSelectedCount: Int { groups.reduce(0) { $0 + $1.selectedCount } }

    // MARK: 扫描

    static func distinctRoots(_ roots: [URL]) -> [URL] {
        let sorted = roots.map { $0.resolvingSymlinksInPath().standardizedFileURL }
            .sorted { $0.pathComponents.count < $1.pathComponents.count }
        return sorted.reduce(into: [URL]()) { result, root in
            if !result.contains(where: { root.pathComponents.starts(with: $0.pathComponents) }) {
                result.append(root)
            }
        }
    }

    func scan(roots: [URL]) {
        guard phase != .cleaning, !roots.isEmpty else { return }
        scanTask?.cancel()
        let directories = Self.distinctRoots(roots)
        scanRoots = directories
        scannedCount = 0
        report = nil
        groups = []
        phase = .scanning("准备中…")

        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let items = self.walk(roots: directories)
            let grouped = Dictionary(grouping: items, by: \.ecosystem)
                .map { PurgeGroup(ecosystem: $0.key, items: $0.value.sorted { $0.size > $1.size }) }
                .sorted { $0.totalSize > $1.totalSize }
            await MainActor.run {
                if !Task.isCancelled {
                    self.groups = grouped
                    self.phase = .ready
                }
            }
        }
    }

    func cancel() {
        scanTask?.cancel()
        phase = .idle
    }

    /// 深度优先遍历,命中产物目录即收录并剪枝(不再深入)。
    private func walk(roots: [URL]) -> [PurgeItem] {
        let fm = FileManager.default
        let whitelist = WhitelistStore.shared
        var results: [PurgeItem] = []
        var stack: [(URL, Int)] = roots.map { ($0, 0) }
        var scanned = 0

        while let (dir, depth) = stack.popLast() {
            if Task.isCancelled { break }
            if depth > 9 { continue }
            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            ) else { continue }

            let siblingNames = Set(children.map(\.lastPathComponent))
            var descend: [URL] = []

            for child in children {
                guard let v = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      v.isSymbolicLink != true, v.isDirectory == true else { continue }
                let name = child.lastPathComponent

                if let rule = Self.rules.first(where: {
                    $0.dirName == name && ($0.markers.isEmpty || $0.markers.contains(where: siblingNames.contains))
                }) {
                    if !whitelist.contains(child) {
                        let size = DiskUtils.allocatedSize(of: child)
                        if size > 0 {
                            results.append(PurgeItem(url: child, projectName: dir.lastPathComponent,
                                                     label: rule.label, ecosystem: rule.ecosystem,
                                                     size: size, isSelected: rule.safeDefault))
                        }
                    }
                    continue // 剪枝:不深入产物目录内部
                }

                if Self.skipNames.contains(name) { continue }
                // 未命中规则的隐藏目录(.git/.idea/.config 等)不深入
                if name.hasPrefix(".") { continue }
                descend.append(child)
            }

            scanned += 1
            if scanned % 40 == 0 {
                let count = scanned
                let current = dir.lastPathComponent
                Task { @MainActor in
                    self.scannedCount = count
                    if case .scanning = self.phase { self.phase = .scanning("正在扫描 \(current)…") }
                }
            }
            stack.append(contentsOf: descend.map { ($0, depth + 1) })
        }
        return results
    }

    // MARK: 清理

    func clean() {
        guard phase == .ready else { return }
        phase = .cleaning

        let selected: [PurgeItem] = groups.flatMap { $0.items.filter(\.isSelected) }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            var report = CleanReport()
            for item in selected {
                do {
                    try DiskUtils.trash(item.url)
                    report.freedBytes += item.size
                    report.itemCount += 1
                } catch {
                    report.errors.append("\(item.projectName)/\(item.label):\(error.localizedDescription)")
                }
            }
            OperationLog.shared.record(module: Module.purge.title,
                                       detail: "清理工程产物 \(report.itemCount) 项",
                                       itemCount: report.itemCount, freedBytes: report.freedBytes)
            let final = report
            await MainActor.run {
                self.report = final
                self.phase = .idle
                self.groups = []
            }
        }
    }

    // MARK: 选择操作

    func setAll(in ecosystem: String, selected: Bool) {
        guard let gi = groups.firstIndex(where: { $0.id == ecosystem }) else { return }
        for ii in groups[gi].items.indices { groups[gi].items[ii].isSelected = selected }
    }

    func addToWhitelist(_ item: PurgeItem) {
        WhitelistStore.shared.add(item.url)
        for gi in groups.indices { groups[gi].items.removeAll { $0.id == item.id } }
        groups.removeAll { $0.items.isEmpty }
    }
}
