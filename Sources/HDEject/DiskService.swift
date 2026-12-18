import Foundation

struct ExternalDrive: Identifiable, Equatable, Sendable {
    var id: String { mountPoint }
    let name: String
    let mountPoint: String
    let capacityLabel: String
}

enum EjectResult: Sendable {
    case success
    case busy(String)
    case failure(String)
}

enum DiskService {
    private static let resourceKeys: [URLResourceKey] = [
        .volumeNameKey,
        .volumeIsLocalKey,
        .volumeIsInternalKey,
        .volumeIsRemovableKey,
        .volumeIsEjectableKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeTotalCapacityKey
    ]

    static func listExternalDrives() -> [ExternalDrive] {
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: resourceKeys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useTB, .useMB]
        formatter.countStyle = .file

        return urls.compactMap { url -> ExternalDrive? in
            let path = url.path
            guard path.hasPrefix("/Volumes/"), path != "/" else { return nil }

            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else {
                return nil
            }

            let isLocal = values.volumeIsLocal ?? true
            let isInternal = values.volumeIsInternal ?? true
            let isRemovable = values.volumeIsRemovable ?? false
            let isEjectable = values.volumeIsEjectable ?? false

            guard isLocal, (!isInternal || isRemovable || isEjectable) else {
                return nil
            }

            let name = values.volumeName ?? url.lastPathComponent
            let capacityLabel = formatCapacity(
                available: values.volumeAvailableCapacityForImportantUsage,
                total: values.volumeTotalCapacity.map(Int64.init),
                formatter: formatter
            )

            return ExternalDrive(
                name: name,
                mountPoint: path,
                capacityLabel: capacityLabel
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func eject(mountPoint: String) async -> EjectResult {
        await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
            process.arguments = ["eject", mountPoint]

            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return .failure("Falha ao executar diskutil: \(error.localizedDescription)")
            }

            let outText = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let combined = [outText, errText]
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if process.terminationStatus == 0 {
                return .success
            }

            let lower = combined.lowercased()
            let busyIndicators = [
                "in use",
                "busy",
                "failed to unmount",
                "could not be unmounted",
                "dissented by pid"
            ]
            if busyIndicators.contains(where: { lower.contains($0) }) {
                return .busy(combined)
            }

            return .failure(combined.isEmpty ? "Erro desconhecido (código \(process.terminationStatus))." : combined)
        }.value
    }

    private static func formatCapacity(
        available: Int64?,
        total: Int64?,
        formatter: ByteCountFormatter
    ) -> String {
        switch (available, total) {
        case let (.some(avail), .some(tot)) where tot > 0:
            let availStr = formatter.string(fromByteCount: avail)
            let totStr = formatter.string(fromByteCount: tot)
            return "\(availStr) livres de \(totStr)"
        case let (_, .some(tot)) where tot > 0:
            return formatter.string(fromByteCount: tot)
        default:
            return "Volume externo"
        }
    }
}
