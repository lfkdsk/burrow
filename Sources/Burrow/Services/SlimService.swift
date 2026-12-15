import Foundation

struct SlimCandidate: Identifiable, Equatable {
    let path: String
    let bytes: Int64
    let fingerprint: String
    var id: String { path }
    var name: String { URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent }
}

extension MoleCLI {
    func scanSlim() throws -> [SlimCandidate] {
        let rows = try slimBridge([])
        var seen = Set<String>()
        return try rows.map { row in
            guard row.count == 3, row[0].hasPrefix("/"), row[0].hasSuffix(".app"),
                  seen.insert(row[0]).inserted, let bytes = Int64(row[1]), bytes > 0,
                  row[2].count == 64 else { throw Failure.command("应用清单格式异常，请重新扫描。") }
            return SlimCandidate(path: row[0], bytes: bytes, fingerprint: row[2])
        }
    }

    func slim(_ selected: [SlimCandidate]) throws -> [String: String] {
        guard !selected.isEmpty else { return [:] }
        let rows = try slimBridge(selected)
        guard rows.count == selected.count else { throw Failure.command("处理结果不完整，请重新扫描。") }
        var results = [String: String]()
        for (item, row) in zip(selected, rows) {
            guard row.count == 2, row[0] == item.path else { throw Failure.command("无法核对处理结果，请重新扫描。") }
            results[item.path] = row[1]
        }
        return results
    }

    private func slimBridge(_ selected: [SlimCandidate]) throws -> [[String]] {
        guard try version() == "1.77.0" else { throw Failure.command("应用内瘦身目前需要 Mole 1.77.0。") }
        let root = executable.resolvingSymlinksInPath().deletingLastPathComponent()
        let script = root.appendingPathComponent("bin/slim.sh")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", Self.slimAdapter, "Burrow", script.path] + selected.flatMap { [$0.path, $0.fingerprint] }
        process.environment = ["HOME": FileManager.default.homeDirectoryForCurrentUser.path,
                               "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
                               "NO_COLOR": "1", "TMPDIR": FileManager.default.temporaryDirectory.path]
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            switch process.terminationStatus {
            case 41: throw Failure.command("未找到匹配的 Mole 1.77.0 瘦身脚本。")
            case 42: throw Failure.command("应用瘦身只适用于 Apple Silicon。")
            default: throw Failure.command("Mole 瘦身任务中断，请重新扫描并核对应用和废纸篓。")
            }
        }
        return text.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
    }

    private static let slimAdapter = #"""
    set -euo pipefail
    exec 3>&1 1>/dev/null
    script=$1
    shift
    digest=$(/usr/bin/shasum -a 256 "$script") || exit 41
    [[ ${digest%% *} == a0b1b5f4cd15f63eeac9a4b7f070e8cf49c236f00153b83f46da8e50f39f1bae ]] || exit 41
    [[ $(/usr/sbin/sysctl -n hw.optional.arm64) == 1 ]] || exit 42
    targets=("$@")
    count=$#
    set --
    if (( count == 0 )); then set -- --dry-run; fi
    source "$script"
    fingerprint() {
        { printf '%s\0' "${SLIM_APP_IDENTITIES[$1]}" "${SLIM_APP_TEAMS[$1]}" "${SLIM_APP_BYTES[$1]}"; cat "${SLIM_APP_PLANS[$1]}"; } | /usr/bin/shasum -a 256 | cut -d' ' -f1
    }
    if (( count == 0 )); then
        for ((idx=0; idx<${#SLIM_APP_PATHS[@]}; idx++)); do
            key=$(fingerprint "$idx")
            printf '%s\t%s\t%s\n' "${SLIM_APP_PATHS[idx]}" "${SLIM_APP_BYTES[idx]}" "$key" >&3
        done
        exit 0
    fi
    slim_start_operation_session
    for ((pos=0; pos<count; pos+=2)); do
        result='应用已变化或不再符合条件，已跳过'
        for ((idx=0; idx<${#SLIM_APP_PATHS[@]}; idx++)); do
            [[ ${SLIM_APP_PATHS[idx]} == "${targets[pos]}" ]] || continue
            key=$(fingerprint "$idx")
            [[ $key == "${targets[pos+1]}" ]] || break
            before=$total_slimmed
            slim_one_app "$idx" || exit 43
            if (( total_slimmed > before )); then
                result='已瘦身'
            else
                result="未替换 · ${SLIM_FAILED_REASONS[total_failed-1]}"
            fi
            break
        done
        printf '%s\t%s\n' "${targets[pos]}" "$result" >&3
    done
    slim_end_operation_session
    """#
}
