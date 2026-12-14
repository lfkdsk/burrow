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
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(History.self, from: run(["history", "--json", "--limit", "20"]))
    }

    func update() throws {
        _ = try version()
        _ = try run(["update"])
    }

    private func run(_ arguments: [String]) throws -> Data {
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
        if arguments == ["update"] { process.standardError = output }
        else { process.standardError = FileHandle.nullDevice }
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = arguments == ["update"] ? String(decoding: data.suffix(500), as: UTF8.self) : ""
            throw Failure.command("Mole 命令失败（\(process.terminationStatus)），请在终端运行 mo \(arguments.joined(separator: " "))。\n\(detail)")
        }
        return data
    }
}
