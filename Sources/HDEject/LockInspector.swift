import AppKit
import Darwin
import Foundation

struct DiskBlocker: Identifiable, Equatable {
    let id: String
    let displayName: String
    let processPID: pid_t
    let allPIDs: [pid_t]
    let appPID: pid_t?
    let icon: NSImage?
    let isGUIApp: Bool
    let isColimaGroup: Bool
    let launchAgentPlistPath: String?
    let openPaths: [String]
    let hint: String?
    let children: [DiskBlocker]

    static func == (lhs: DiskBlocker, rhs: DiskBlocker) -> Bool {
        lhs.id == rhs.id &&
        lhs.displayName == rhs.displayName &&
        lhs.processPID == rhs.processPID &&
        lhs.allPIDs == rhs.allPIDs &&
        lhs.appPID == rhs.appPID &&
        lhs.isGUIApp == rhs.isGUIApp &&
        lhs.isColimaGroup == rhs.isColimaGroup &&
        lhs.launchAgentPlistPath == rhs.launchAgentPlistPath &&
        lhs.openPaths == rhs.openPaths &&
        lhs.hint == rhs.hint &&
        lhs.children == rhs.children
    }
}

enum LockInspector {
    private struct RawLsofRecord: Sendable {
        let pid: pid_t
        let command: String
        let paths: [String]
    }

    @MainActor
    static func findBlockers(for mountPoint: String, dissentedOutput: String? = nil) async -> [DiskBlocker] {
        var rawRecords = await runLsof(mountPoint: mountPoint)
        if let pid = parseDissentedPID(from: dissentedOutput),
           isProcessAlive(pid),
           !rawRecords.contains(where: { $0.pid == pid }) {
            let cmd = processName(for: pid) ?? "PID \(pid)"
            rawRecords.append(RawLsofRecord(pid: pid, command: cmd, paths: []))
        }
        return groupRecords(rawRecords)
    }

    private static func parseDissentedPID(from output: String?) -> pid_t? {
        guard let output else { return nil }
        guard let range = output.range(of: #"dissented by PID\s+(\d+)"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let match = String(output[range])
        let digits = match.split(whereSeparator: { !$0.isNumber }).last
        return digits.flatMap { pid_t($0) }
    }

    private static func isProcessAlive(_ pid: pid_t) -> Bool {
        if kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    private static func processName(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 256)
        let len = proc_name(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return nil }
        let bytes = buffer.prefix(Int(len)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    @MainActor
    static func activateApp(pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            return false
        }
        return app.activate()
    }

    @MainActor
    static func terminateBlocker(_ blocker: DiskBlocker) -> Bool {
        if let plistPath = blocker.launchAgentPlistPath {
            return bootoutLaunchAgent(plistPath: plistPath)
        }

        if let appPID = blocker.appPID,
           let app = NSRunningApplication(processIdentifier: appPID) {
            if app.terminate() {
                return true
            }
            if app.forceTerminate() {
                return true
            }
        }

        var sentAny = false
        for pid in blocker.allPIDs where pid > 1 {
            if kill(pid, SIGTERM) == 0 {
                sentAny = true
            }
        }
        return sentAny
    }

    private static func bootoutLaunchAgent(plistPath: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", "gui/\(getuid())", plistPath]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    static func isColimaRelated(_ blocker: DiskBlocker) -> Bool {
        if blocker.isColimaGroup {
            return true
        }
        let lowerName = blocker.displayName.lowercased()
        if lowerName == "colima" || lowerName == "limactl" || lowerName.contains("limactl") {
            return true
        }
        return blocker.openPaths.contains { $0.contains("/colima/_lima/") || $0.contains("/colima/default/") }
    }

    static func detectColimaHome(from blockers: [DiskBlocker]) -> String? {
        let allBlockers = blockers + blockers.flatMap(\.children)
        for blocker in allBlockers {
            for path in blocker.openPaths {
                if let range = path.range(of: "/colima/_lima/") {
                    return String(path[..<range.lowerBound]) + "/colima"
                }
                if let range = path.range(of: "/colima/default/") {
                    return String(path[..<range.lowerBound]) + "/colima"
                }
            }
        }
        return nil
    }

    static func stopColima(colimaHome: String?) async -> (success: Bool, message: String) {
        await Task.detached(priority: .userInitiated) {
            let candidates = ["/opt/homebrew/bin/colima", "/usr/local/bin/colima"]
            guard let executable = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
                return (false, "Binário do colima não encontrado em /opt/homebrew/bin ou /usr/local/bin.")
            }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = ["stop"]

            var env = ProcessInfo.processInfo.environment
            let defaultPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = env["PATH"].map { "\($0):\(defaultPath)" } ?? defaultPath
            if let colimaHome {
                env["COLIMA_HOME"] = colimaHome
            }
            process.environment = env

            let stderr = Pipe()
            let stdout = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return (false, "Falha ao executar colima stop: \(error.localizedDescription)")
            }

            if process.terminationStatus == 0 {
                return (true, "Colima parado com segurança.")
            }

            let err = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let out = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let msg = [err, out].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return (false, msg.isEmpty ? "colima stop falhou (código \(process.terminationStatus))." : msg)
        }.value
    }

    private static func runLsof(mountPoint: String) async -> [RawLsofRecord] {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            process.arguments = ["-F", "pcn", "+f", "--", mountPoint]

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            do {
                try process.run()
            } catch {
                return []
            }

            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            guard let output = String(data: data, encoding: .utf8), !output.isEmpty else {
                return []
            }

            return parseLsofOutput(output, selfPID: ProcessInfo.processInfo.processIdentifier)
        }.value
    }

    private static func parseLsofOutput(_ output: String, selfPID: pid_t) -> [RawLsofRecord] {
        var records: [RawLsofRecord] = []
        var currentPID: pid_t?
        var currentCommand: String = ""
        var currentPaths: [String] = []

        func flush() {
            guard let pid = currentPID, pid != selfPID else { return }
            records.append(RawLsofRecord(pid: pid, command: currentCommand, paths: currentPaths))
        }

        for line in output.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let prefix = line.first else { continue }
            let value = String(line.dropFirst())

            switch prefix {
            case "p":
                flush()
                currentPID = pid_t(value)
                currentCommand = ""
                currentPaths = []
            case "c":
                currentCommand = value
            case "n":
                if !value.isEmpty && !currentPaths.contains(value) {
                    currentPaths.append(value)
                }
            default:
                break
            }
        }
        flush()

        return records
    }

    @MainActor
    private static func groupRecords(_ records: [RawLsofRecord]) -> [DiskBlocker] {
        struct Bucket {
            var displayName: String
            var processPID: pid_t
            var allPIDs: [pid_t]
            var appPID: pid_t?
            var icon: NSImage?
            var isGUIApp: Bool
            var paths: [String]
            var hint: String?
        }

        var buckets: [String: Bucket] = [:]

        for record in records {
            if let owningApp = resolveOwningApp(for: record.pid) {
                let appPID = owningApp.processIdentifier
                let key = "app-\(appPID)"
                let name = owningApp.localizedName ?? record.command
                let hasWindowedUI = owningApp.activationPolicy == .regular

                if var existing = buckets[key] {
                    if !existing.allPIDs.contains(record.pid) {
                        existing.allPIDs.append(record.pid)
                    }
                    for path in record.paths where !existing.paths.contains(path) {
                        existing.paths.append(path)
                    }
                    buckets[key] = existing
                } else {
                    buckets[key] = Bucket(
                        displayName: name,
                        processPID: record.pid,
                        allPIDs: [record.pid],
                        appPID: appPID,
                        icon: owningApp.icon,
                        isGUIApp: hasWindowedUI,
                        paths: record.paths,
                        hint: hasWindowedUI ? nil : "Extensão / processo em 2º plano"
                    )
                }
            } else {
                let cmd = record.command.isEmpty ? "PID \(record.pid)" : record.command
                let key = "proc-\(cmd)"
                let hint = systemHint(for: cmd)

                if var existing = buckets[key] {
                    if !existing.allPIDs.contains(record.pid) {
                        existing.allPIDs.append(record.pid)
                    }
                    for path in record.paths where !existing.paths.contains(path) {
                        existing.paths.append(path)
                    }
                    buckets[key] = existing
                } else {
                    buckets[key] = Bucket(
                        displayName: cmd,
                        processPID: record.pid,
                        allPIDs: [record.pid],
                        appPID: nil,
                        icon: nil,
                        isGUIApp: false,
                        paths: record.paths,
                        hint: hint
                    )
                }
            }
        }

        let launchAgents = loadUserLaunchAgents()

        let rawBlockers = buckets.map { key, bucket in
            let matchedAgent = matchLaunchAgent(
                for: bucket.paths,
                isGUIApp: bucket.isGUIApp,
                agents: launchAgents
            )
            return DiskBlocker(
                id: key,
                displayName: matchedAgent?.label ?? bucket.displayName,
                processPID: bucket.processPID,
                allPIDs: bucket.allPIDs,
                appPID: bucket.appPID,
                icon: bucket.icon,
                isGUIApp: bucket.isGUIApp,
                isColimaGroup: false,
                launchAgentPlistPath: matchedAgent?.plistPath,
                openPaths: bucket.paths,
                hint: matchedAgent != nil ? "LaunchAgent (volta no boot)" : bucket.hint,
                children: []
            )
        }

        let colimaChildren = rawBlockers
            .filter { belongsToColima($0) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }

        var finalBlockers = rawBlockers.filter { !belongsToColima($0) }

        if !colimaChildren.isEmpty {
            let allColimaPIDs = colimaChildren.flatMap(\.allPIDs)
            let allColimaPaths = Array(Set(colimaChildren.flatMap(\.openPaths))).sorted()
            let colimaGroup = DiskBlocker(
                id: "group-colima",
                displayName: "Colima",
                processPID: colimaChildren.first?.processPID ?? 0,
                allPIDs: allColimaPIDs,
                appPID: nil,
                icon: nil,
                isGUIApp: false,
                isColimaGroup: true,
                launchAgentPlistPath: nil,
                openPaths: allColimaPaths,
                hint: "\(colimaChildren.count) \(colimaChildren.count == 1 ? "processo" : "processos") da VM",
                children: colimaChildren
            )
            finalBlockers.append(colimaGroup)
        }

        return finalBlockers.sorted { lhs, rhs in
            if lhs.isGUIApp != rhs.isGUIApp {
                return lhs.isGUIApp && !rhs.isGUIApp
            }
            if lhs.isColimaGroup != rhs.isColimaGroup {
                return lhs.isColimaGroup && !rhs.isColimaGroup
            }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private struct UserLaunchAgent {
        let label: String
        let plistPath: String
        let resolvedPaths: [String]
    }

    private static func loadUserLaunchAgents() -> [UserLaunchAgent] {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }

        return files
            .filter { $0.pathExtension == "plist" }
            .compactMap { url -> UserLaunchAgent? in
                guard let data = try? Data(contentsOf: url),
                      let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                      let label = dict["Label"] as? String else {
                    return nil
                }

                var rawPaths: [String] = []
                if let wd = dict["WorkingDirectory"] as? String {
                    rawPaths.append(wd)
                }
                if let args = dict["ProgramArguments"] as? [String] {
                    rawPaths.append(contentsOf: args.filter { $0.hasPrefix("/") })
                }

                let resolved = rawPaths.map {
                    URL(fileURLWithPath: $0).resolvingSymlinksInPath().path
                }
                return UserLaunchAgent(label: label, plistPath: url.path, resolvedPaths: resolved)
            }
    }

    private static func matchLaunchAgent(
        for openPaths: [String],
        isGUIApp: Bool,
        agents: [UserLaunchAgent]
    ) -> UserLaunchAgent? {
        guard !isGUIApp, !openPaths.isEmpty else { return nil }
        return agents.first { agent in
            agent.resolvedPaths.contains { agentPath in
                openPaths.contains { openPath in
                    openPath == agentPath || openPath.hasPrefix(agentPath + "/")
                }
            }
        }
    }

    private static func belongsToColima(_ blocker: DiskBlocker) -> Bool {
        if isColimaRelated(blocker) {
            return true
        }
        for pid in blocker.allPIDs where hasColimaAncestor(pid: pid) {
            return true
        }
        return false
    }

    private static func hasColimaAncestor(pid: pid_t) -> Bool {
        var currentPID = pid
        for _ in 0..<8 {
            if currentPID <= 1 { break }
            if let name = processName(for: currentPID)?.lowercased(),
               name == "colima" || name == "limactl" {
                return true
            }
            guard let parent = parentPID(of: currentPID), parent != currentPID else {
                break
            }
            currentPID = parent
        }
        return false
    }

    @MainActor
    private static func resolveOwningApp(for pid: pid_t) -> NSRunningApplication? {
        var currentPID = pid
        var fallbackApp: NSRunningApplication?

        for _ in 0..<8 {
            if currentPID <= 1 { break }

            if let app = NSRunningApplication(processIdentifier: currentPID) {
                if app.activationPolicy == .regular {
                    return app
                }
                if fallbackApp == nil && app.localizedName != nil {
                    fallbackApp = app
                }
            }

            guard let parent = parentPID(of: currentPID), parent != currentPID else {
                break
            }
            currentPID = parent
        }

        return fallbackApp
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard result == size else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private static func systemHint(for command: String) -> String? {
        let lower = command.lowercased()
        if lower.hasPrefix("mds") || lower.contains("mdworker") {
            return "Indexação do Spotlight"
        }
        if lower.contains("backupd") {
            return "Time Machine em execução"
        }
        if lower.contains("quicklook") {
            return "Pré-visualização do Finder"
        }
        return "Processo em segundo plano"
    }
}
