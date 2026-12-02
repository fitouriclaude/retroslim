import AppKit
import SwiftUI

/// Zeile für ein HD-Texturpaket: Infos, Fortschritt, Installieren/Entfernen.
struct TexturePackRow: View {
    @Environment(ConfigStore.self) private var store
    @Environment(TextureService.self) private var textures
    let pack: HDTexturePack
    let game: Game?
    var showGame = false

    var body: some View {
        let state = textures.states[pack.id] ?? .idle
        let installed = textures.installedLocation(pack, game: game, config: store.config)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: installed != nil ? "checkmark.seal.fill" : "square.stack.3d.up.fill")
                .font(.system(size: 20))
                .foregroundStyle(installed != nil ? Color.green : Theme.accent)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(pack.title).font(.system(size: 14, weight: .semibold))
                if let note = pack.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                if let reason = textures.textureTarget(for: pack)?.unavailable {
                    Text(reason).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    if let author = pack.author { Text("von \(author)") }
                    Text("·")
                    Text(pack.orderedIDs.map { $0.region == "*" ? $0.id : "\($0.id) (\(regionName($0.region)))" }.joined(separator: ", "))
                    if let size = pack.sizeMB { Text("· ca. \(size) MB") }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if showGame {
                    Text(game.map { "In deiner Sammlung: \($0.title)" } ?? "Nicht in deiner Sammlung")
                        .font(.caption2)
                        .foregroundStyle(game == nil ? Color.secondary : Theme.accent)
                }
                TextureStateText(state: state)
            }
            Spacer(minLength: 8)
            controls(state: state, installed: installed)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func controls(state: TextureService.State, installed: URL?) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            switch state {
            case .downloading(let fraction, _):
                HStack(spacing: 8) {
                    if let fraction { ProgressView(value: fraction).frame(width: 110) } else { ProgressView().controlSize(.small) }
                    Button { textures.cancel(pack) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).help("Abbrechen")
                }
            case .installing:
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Entpacken …").font(.caption) }
            default:
                if let installed {
                    HStack(spacing: 8) {
                        Button("Im Finder") { NSWorkspace.shared.activateFileViewerSelecting([installed]) }
                        Button("Entfernen", role: .destructive) { textures.remove(pack, config: store.config) }
                    }
                    .controlSize(.small)
                } else if let reason = textures.textureTarget(for: pack)?.unavailable {
                    Text("Derzeit nicht nutzbar")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .help(reason)
                } else {
                    Button { textures.install(pack, for: game, config: store.config) } label: {
                        Label("Installieren", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(PillButtonStyle())
                }
            }
            if let page = pack.page, let url = URL(string: page) {
                Link("Projektseite", destination: url).font(.caption2)
            }
        }
    }

    private func regionName(_ region: String) -> String {
        ["USA": "USA", "Europe": "Europa", "Japan": "Japan", "Asia": "Asien"][region] ?? region
    }
}

struct TextureStateText: View {
    let state: TextureService.State

    var body: some View {
        switch state {
        case .idle, .installing:
            EmptyView()
        case .downloading(_, let text):
            Text(text).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        case .done(let message):
            Text(message).font(.caption).foregroundStyle(.green).fixedSize(horizontal: false, vertical: true)
        case .failed(let message):
            Text(message).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Abschnitt in den Spieldetails: passende HD-Pakete für genau dieses Spiel.
struct GameTextureSection: View {
    @Environment(ConfigStore.self) private var store
    @Environment(TextureService.self) private var textures
    let game: Game

    var body: some View {
        let packs = store.config.textures.enabled ? textures.packs(for: game) : []
        if !packs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("HD-Texturen").font(Theme.font(20, .bold))
                    Text("per Klick").font(.caption.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.15), in: Capsule())
                        .foregroundStyle(Theme.accent)
                }
                ForEach(packs) { pack in
                    TexturePackRow(pack: pack, game: game)
                }
            }
            .padding(20)
            .card()
        }
    }
}
