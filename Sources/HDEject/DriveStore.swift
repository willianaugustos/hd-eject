import AppKit
import Foundation
import Observation

enum DriveState: Equatable {
    case mounted
    case ejecting
    case waitingForRelease
    case ejected
    case error(String)
}

struct DriveItem: Identifiable, Equatable {
    var id: String { drive.mountPoint }
    let drive: ExternalDrive
    var state: DriveState = .mounted
    var blockers: [DiskBlocker] = []
    var systemBlockedNote: String?
    var isStoppingColima: Bool = false

    var hasColima: Bool {
        blockers.contains { LockInspector.isColimaRelated($0) }
    }
}

@MainActor
@Observable
final class DriveStore {
    var items: [DriveItem] = []
    var statusMessage: String?

    var hasEjectableDrives: Bool {
        items.contains { item in
            switch item.state {
            case .mounted, .error:
                return true
            case .ejecting, .waitingForRelease, .ejected:
                return false
            }
        }
    }

    private var watchTasks: [String: Task<Void, Never>] = [:]
    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?

    init() {
        refreshDrives()
        observeVolumeNotifications()
    }

    func refreshDrives() {
        let currentDrives = DiskService.listExternalDrives()
        let existingByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })

        items = currentDrives.map { drive in
            if var existing = existingByID[drive.mountPoint] {
                existing = DriveItem(
                    drive: drive,
                    state: existing.state,
                    blockers: existing.blockers,
                    systemBlockedNote: existing.systemBlockedNote
                )
                return existing
            }
            return DriveItem(drive: drive)
        }

        let validIDs = Set(currentDrives.map(\.mountPoint))
        for (id, task) in watchTasks where !validIDs.contains(id) {
            task.cancel()
            watchTasks.removeValue(forKey: id)
        }

        refreshWaitingBlockers()
    }

    func refreshWaitingBlockers() {
        let waiting = items.filter { $0.state == .waitingForRelease }
        guard !waiting.isEmpty else { return }

        Task {
            for item in waiting {
                let blockers = await LockInspector.findBlockers(for: item.drive.mountPoint)
                guard let index = items.firstIndex(where: { $0.id == item.id }),
                      items[index].state == .waitingForRelease else {
                    continue
                }
                items[index].blockers = blockers
            }
        }
    }

    func requestEject(driveID: String) {
        guard let index = items.firstIndex(where: { $0.id == driveID }) else { return }
        let mountPoint = items[index].drive.mountPoint
        let driveName = items[index].drive.name

        items[index].state = .ejecting
        items[index].systemBlockedNote = nil
        statusMessage = "Tentando ejetar \(driveName)..."

        Task {
            let result = await DiskService.eject(mountPoint: mountPoint)
            await handleEjectResult(result, driveID: driveID, driveName: driveName, mountPoint: mountPoint)
        }
    }

    func requestEjectAll() {
        let targets = items.filter { item in
            switch item.state {
            case .mounted, .error:
                return true
            case .ejecting, .waitingForRelease, .ejected:
                return false
            }
        }
        guard !targets.isEmpty else { return }

        statusMessage = "Tentando ejetar todos os discos..."
        for item in targets {
            requestEject(driveID: item.id)
        }
    }

    func cancelWaiting(driveID: String) {
        watchTasks[driveID]?.cancel()
        watchTasks.removeValue(forKey: driveID)

        guard let index = items.firstIndex(where: { $0.id == driveID }) else { return }
        items[index].state = .mounted
        items[index].blockers = []
        items[index].systemBlockedNote = nil
        statusMessage = nil
    }

    func focusBlocker(_ blocker: DiskBlocker) {
        guard let appPID = blocker.appPID else {
            statusMessage = "\(blocker.displayName) roda em segundo plano sem janela."
            return
        }

        if LockInspector.activateApp(pid: appPID) {
            statusMessage = "Alternado para \(blocker.displayName)."
        } else {
            statusMessage = "Não foi possível focar em \(blocker.displayName)."
        }
    }

    func terminateBlocker(_ blocker: DiskBlocker, driveID: String) {
        if LockInspector.terminateBlocker(blocker) {
            statusMessage = "Finalizando \(blocker.displayName)..."
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                refreshWaitingBlockers()
            }
        } else {
            statusMessage = "Não foi possível finalizar \(blocker.displayName) (sem permissão ou já encerrado)."
        }
    }

    func stopColima(driveID: String) {
        guard let index = items.firstIndex(where: { $0.id == driveID }),
              !items[index].isStoppingColima else {
            return
        }

        let colimaHome = LockInspector.detectColimaHome(from: items[index].blockers)
        items[index].isStoppingColima = true
        statusMessage = "Executando colima stop..."

        Task {
            let result = await LockInspector.stopColima(colimaHome: colimaHome)
            if let currentIndex = items.firstIndex(where: { $0.id == driveID }) {
                items[currentIndex].isStoppingColima = false
            }
            statusMessage = result.message
            refreshWaitingBlockers()
        }
    }

    private func handleEjectResult(
        _ result: EjectResult,
        driveID: String,
        driveName: String,
        mountPoint: String
    ) async {
        switch result {
        case .success:
            watchTasks[driveID]?.cancel()
            watchTasks.removeValue(forKey: driveID)
            if let index = items.firstIndex(where: { $0.id == driveID }) {
                items[index].state = .ejected
                items[index].blockers = []
                items[index].systemBlockedNote = nil
            }
            statusMessage = "\(driveName) ejetado com segurança."
            try? await Task.sleep(for: .seconds(2))
            refreshDrives()

        case .busy(let rawMessage):
            let blockers = await LockInspector.findBlockers(for: mountPoint, dissentedOutput: rawMessage)
            guard let index = items.firstIndex(where: { $0.id == driveID }) else { return }
            items[index].state = .waitingForRelease
            items[index].blockers = blockers
            items[index].systemBlockedNote = blockers.isEmpty
                ? "Ocupado por processo do sistema (ex: Spotlight ou Time Machine)."
                : nil
            statusMessage = blockers.isEmpty
                ? "\(driveName) ocupado pelo sistema. Tentando novamente..."
                : "Feche os apps abaixo para ejetar \(driveName) automaticamente."
            startWatching(driveID: driveID, mountPoint: mountPoint, driveName: driveName, lastDissentedOutput: rawMessage)

        case .failure(let errorText):
            watchTasks[driveID]?.cancel()
            watchTasks.removeValue(forKey: driveID)
            if let index = items.firstIndex(where: { $0.id == driveID }) {
                items[index].state = .error(errorText)
            }
            statusMessage = errorText
        }
    }

    private func startWatching(driveID: String, mountPoint: String, driveName: String, lastDissentedOutput: String? = nil) {
        watchTasks[driveID]?.cancel()

        watchTasks[driveID] = Task {
            var dissentedOutput = lastDissentedOutput
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { break }

                guard FileManager.default.fileExists(atPath: mountPoint) else {
                    refreshDrives()
                    break
                }

                let blockers = await LockInspector.findBlockers(for: mountPoint, dissentedOutput: dissentedOutput)
                guard let index = items.firstIndex(where: { $0.id == driveID }),
                      items[index].state == .waitingForRelease else {
                    break
                }

                items[index].blockers = blockers

                if blockers.isEmpty {
                    items[index].state = .ejecting
                    let result = await DiskService.eject(mountPoint: mountPoint)
                    if case .success = result {
                        await handleEjectResult(result, driveID: driveID, driveName: driveName, mountPoint: mountPoint)
                        break
                    } else if case .busy(let newMessage) = result {
                        dissentedOutput = newMessage
                        if let idx = items.firstIndex(where: { $0.id == driveID }) {
                            items[idx].state = .waitingForRelease
                            items[idx].systemBlockedNote = "Ocupado por processo do sistema (ex: Spotlight ou Time Machine)."
                        }
                    } else {
                        await handleEjectResult(result, driveID: driveID, driveName: driveName, mountPoint: mountPoint)
                        break
                    }
                } else {
                    dissentedOutput = nil
                    items[index].systemBlockedNote = nil
                }
            }
        }
    }

    private func observeVolumeNotifications() {
        let center = NSWorkspace.shared.notificationCenter
        mountObserver = center.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDrives()
            }
        }
        unmountObserver = center.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshDrives()
            }
        }
    }
}
