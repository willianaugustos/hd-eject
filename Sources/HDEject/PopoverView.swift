import AppKit
import SwiftUI

struct PopoverView: View {
    @Bindable var store: DriveStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let message = store.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            }

            if store.items.isEmpty {
                emptyState
            } else {
                VStack(spacing: 10) {
                    ForEach(store.items) { item in
                        DriveCardView(item: item, store: store)
                    }
                }
            }

            Divider()

            footer
        }
        .padding(14)
        .frame(width: 360)
        .onAppear {
            store.refreshDrives()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label("HD Eject", systemImage: "eject.circle.fill")
                .font(.headline)

            Spacer()

            if store.items.count > 1 {
                Button("Ejetar todos") {
                    store.requestEjectAll()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .focusEffectDisabled()
                .disabled(!store.hasEjectableDrives)
            }

            Button {
                store.refreshDrives()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .focusEffectDisabled()
            .help("Atualizar discos")
        }
    }

    private var emptyState: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.badge.minus")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Nenhum disco externo conectado")
                    .font(.subheadline.weight(.medium))
                Text("Conecte um HD ou SSD USB para gerenciar a ejeção.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var footer: some View {
        HStack {
            Text("\(store.items.count) \(store.items.count == 1 ? "disco externo" : "discos externos")")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Sair") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .focusEffectDisabled()
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

private struct DriveCardView: View {
    let item: DriveItem
    let store: DriveStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: item.state == .ejected ? "externaldrive.badge.checkmark" : "externaldrive.fill")
                    .font(.title3)
                    .foregroundStyle(item.state == .ejected ? .green : .accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.drive.name)
                        .font(.subheadline.weight(.semibold))
                    Text(item.drive.capacityLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                actionButton
            }

            if item.state == .waitingForRelease {
                Divider()
                waitingSection
            } else if case .error(let message) = item.state {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(.separator.opacity(0.5), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var actionButton: some View {
        switch item.state {
        case .mounted, .error:
            Button("Ejetar") {
                store.requestEject(driveID: item.id)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

        case .waitingForRelease:
            Button("Cancelar") {
                store.cancelWaiting(driveID: item.id)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

        case .ejecting:
            ProgressView()
                .controlSize(.small)

        case .ejected:
            Label("Ejetado", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
        }
    }

    private var waitingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.blockers.isEmpty ? "Aguardando sistema" : "Apps usando o disco (\(item.blockers.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Spacer()
                Text("Ejeta ao zerar")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let note = item.systemBlockedNote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if item.blockers.count > 6 {
                ScrollView {
                    blockersList
                }
                .frame(height: 240)
            } else {
                blockersList
            }
        }
    }

    private var blockersList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(item.blockers) { blocker in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        if blocker.isColimaGroup {
                            Image(systemName: "shippingbox.fill")
                                .frame(width: 18, height: 18)
                                .foregroundStyle(.blue)
                        } else if let icon = blocker.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "gearshape")
                                .frame(width: 18, height: 18)
                                .foregroundStyle(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(blocker.displayName)
                                .font(.caption.weight(.medium))
                            if blocker.isColimaGroup, let hint = blocker.hint {
                                Text(hint)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            } else if let firstPath = blocker.openPaths.first {
                                Text(blocker.openPaths.count > 1 ? "\(firstPath) (+\(blocker.openPaths.count - 1))" : firstPath)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            } else if let hint = blocker.hint {
                                Text(hint)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        if blocker.isColimaGroup {
                            if item.isStoppingColima {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Button("Parar Colima") {
                                    store.stopColima(driveID: item.id)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                            }
                        } else if blocker.isGUIApp {
                            Button("Alternar") {
                                store.focusBlocker(blocker)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        } else {
                            Button(blocker.launchAgentPlistPath != nil ? "Parar serviço" : "Finalizar") {
                                store.terminateBlocker(blocker, driveID: item.id)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.mini)
                        }
                    }
                    .padding(.vertical, 3)

                    if !blocker.children.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(blocker.children) { child in
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    Text(child.displayName)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    if let firstPath = child.openPaths.first {
                                        Text(child.openPaths.count > 1 ? "\(firstPath) (+\(child.openPaths.count - 1))" : firstPath)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .padding(.leading, 22)
                        .padding(.bottom, 4)
                    }
                }
            }
        }
    }
}
