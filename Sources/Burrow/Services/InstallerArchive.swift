import Foundation

enum InstallerArchive {
    static func containsInstaller(_ url: URL) -> Bool {
        guard url.path.rangeOfCharacter(from: CharacterSet(charactersIn: "[*?\\")) == nil else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-Z1", url.path]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { return false }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
            if process.isRunning { process.terminate() }
        }
        let reader = output.fileHandleForReading
        let limit = 4 * 1024 * 1024
        var listing = Data()
        while true {
            let chunk = reader.availableData
            if chunk.isEmpty { break }
            guard listing.count + chunk.count <= limit else {
                reader.closeFile()
                if process.isRunning { process.terminate() }
                process.waitUntilExit()
                return false
            }
            listing.append(chunk)
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return false }
        let extensions = [".app", ".pkg", ".dmg", ".xip"]
        return String(decoding: listing, as: UTF8.self).split(separator: "\n", maxSplits: 50).prefix(50).contains { entry in
            entry.split(separator: "/").contains { component in
                extensions.contains { component.lowercased().hasSuffix($0) }
            }
        }
    }
}
