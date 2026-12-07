import SwiftUI

/// Settings → General: the eXo collections in the library, a search for ones on other drives, and – for anyone
/// without one – where to get eXoDOS (RetroSlim never downloads eXo collections itself).
struct ExoCollectionsSection: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @State private var searching = false
    @State private var found: [URL]?

    static let exoSite = URL(string: "https://www.retro-exo.com")!

    private struct Collection: Identifiable {
        let root: URL
        var counts: [String: Int]
        var id: String { root.path }
    }

    /// Collections in the library, with games per system (from the last scan).
    private var collections: [Collection] {
        var byRoot: [String: Collection] = [:]
        for game in library.allGames where ExoKind.forSystem(game.systemId) != nil
            && game.baseDir.deletingLastPathComponent().lastPathComponent == "eXo" {
            let root = game.baseDir.deletingLastPathComponent().deletingLastPathComponent()
            byRoot[root.path, default: Collection(root: root, counts: [:])].counts[game.systemId, default: 0] += 1
        }
        return byRoot.values.sorted { $0.root.path < $1.root.path }
    }

    var body: some View {
        let list = collections
        Section {
            ForEach(list) { collection in
                HStack(spacing: 10) {
                    Image(systemName: "shippingbox.fill").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(summary(collection))
                        Text(collection.root.path.abbreviatingTilde)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([collection.root]) }
                }
            }
            if let found {
                if found.isEmpty {
                    Text("Nothing turned up on your drives. External drive not plugged in?")
                        .foregroundStyle(.secondary)
                }
                ForEach(found, id: \.path) { root in
                    HStack(spacing: 10) {
                        Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kindNames(ExoCollection.kinds(at: root)))
                            Text(root.path.abbreviatingTilde)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Button("Add") {
                            if !store.config.libraryFolders.contains(root.path) { store.config.libraryFolders.append(root.path) }
                            self.found?.removeAll { $0 == root }
                        }
                    }
                }
            }
            HStack {
                Button(searching ? "Looking …" : "Find collections on this Mac") { search() }
                    .disabled(searching)
                Button("Add folder …") {
                    for path in choosePath(directory: true, multiple: false) {
                        let root = ExoCollection.root(containing: URL(fileURLWithPath: path))?.path ?? path
                        if !store.config.libraryFolders.contains(root) { store.config.libraryFolders.append(root) }
                    }
                }
                Spacer()
                if searching { ProgressView().controlSize(.small) }
            }
        } header: {
            Text("eXo collections")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if list.isEmpty {
                    Text("Have eXoDOS? It’s thousands of DOS games, each one set up by the eXo project. RetroSlim doesn’t download it – grab it from eXo’s site, unpack it anywhere (an external drive is fine), then add the folder here. No setup to run, no Windows needed.")
                } else {
                    Text("Games are unpacked the first time you play them, right inside the collection. Covers, manuals and descriptions come from the collection itself.")
                }
                Link("retro-exo.com", destination: Self.exoSite)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func summary(_ collection: Collection) -> String {
        let parts: [String] = ExoKind.all.compactMap { kind in
            guard let count = collection.counts[kind.systemId] else { return nil }
            return "\(kind.folder) · \(count.formatted()) games"
        }
        return parts.joined(separator: " · ")
    }

    private func kindNames(_ kinds: [ExoKind]) -> String {
        kinds.map(\.folder).joined(separator: " + ")
    }

    private func search() {
        searching = true
        let known = store.config.libraryFolders
        Task {
            let result = await Task.detached(priority: .userInitiated) { ExoCollection.discover(excluding: known) }.value
            found = result
            searching = false
        }
    }
}
