import Foundation

struct MoleCLI {
    struct History: Decodable {
        struct Session: Decodable {
            let command: String
            let startedAt: String
            let endedAt: String?
            let size: String
            let items: Int
            let attribution: String?
            let failedTasks: Int?
        }

        let sessions: [Session]
    }

    enum Failure: LocalizedError {
        case missing, invalidVersion, command(String)

        var errorDescription: String? {
            switch self {
            case .missing: return "未找到 Mole。可在终端运行 brew install mole 后刷新。"
            case .invalidVersion: return "无法确认 Mole 版本，请检查安装路径。"
            case .command(let message): return message
            }
        }
    }

    let executable: URL

    struct Health: Decodable {
        let healthScore: Int?
        let healthScoreMsg: String?
        let uptime: String?
        let zombieCount: Int?
    }

    struct Analysis: Decodable {
        struct Entry: Decodable {
            let path: String
            let size: Int64
            let isDir: Bool?
            let scanStatus: String?
        }
        let totalSize: Int64
        let scanStatus: String?
        let entries: [Entry]
        let largeFiles: [Entry]?
    }

    func health() throws -> Health {
        try decode(["status", "--json"])
    }

    func analyze(_ directory: URL) throws -> Analysis {
        try decode(["analyze", "--json", directory.path])
    }

    private func decode<Result: Decodable>(_ arguments: [String]) throws -> Result {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Result.self, from: run(arguments))
    }

    enum Preview: String {
        case clean, optimize, slim, touchid

        var arguments: [String] { [rawValue, self == .touchid ? "status" : "--dry-run"] }
    }

    func preview(_ command: Preview) throws -> String {
        let data = try run(command.arguments, includeErrors: true)
        return String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[a-zA-Z]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func installed() throws -> MoleCLI {
        let directories = ["/opt/homebrew/bin", "/usr/local/bin",
                           FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path]
        for directory in directories {
            let url = URL(fileURLWithPath: directory).appendingPathComponent("mole")
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return MoleCLI(executable: url)
            }
        }
        throw Failure.missing
    }

    func version() throws -> String {
        let output = String(decoding: try run(["--version"]), as: UTF8.self)
        let prefix = "Mole version "
        guard let line = output.split(whereSeparator: \.isNewline).first,
              line.hasPrefix(prefix), line.count > prefix.count else { throw Failure.invalidVersion }
        return String(line.dropFirst(prefix.count))
    }

    func history() throws -> History {
        try decode(["history", "--json", "--limit", "20"])
    }

    func update() throws {
        _ = try version()
        _ = try run(["update"], includeErrors: true)
    }

    private func run(_ arguments: [String], includeErrors: Bool = false) throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = executable.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        if includeErrors { process.standardError = output }
        else { process.standardError = FileHandle.nullDevice }
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        if arguments != ["update"] {
            DispatchQueue.global().asyncAfter(deadline: .now() + (arguments.first == "status" ? 20 : 300), execute: timeout)
        }
        defer { timeout.cancel() }
        var data = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            guard data.count + chunk.count <= 16 * 1024 * 1024 else {
                output.fileHandleForReading.closeFile()
                if process.isRunning { process.terminate() }
                throw Failure.command("输出超过 16 MiB，请缩小范围或在终端查看。")
            }
            data.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = includeErrors ? String(decoding: data.suffix(500), as: UTF8.self) : ""
            throw Failure.command("Mole 命令失败（\(process.terminationStatus)），请在终端运行 mo \(arguments.joined(separator: " "))。\n\(detail)")
        }
        return data
    }
}
