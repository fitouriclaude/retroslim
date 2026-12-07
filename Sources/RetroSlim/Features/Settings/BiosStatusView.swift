import SwiftUI

/// BIOS check with MD5 verification – one row per known BIOS of the enabled systems.
struct BiosStatusList: View {
    let config: AppConfig
    var onlySystems: Set<String>? = nil
    @State private var results: [BiosCheck.Result] = []
    @State private var checking = false

    private var shown: [BiosCheck.Result] {
        guard let only = onlySystems else { return results }
        return results.filter { only.contains($0.group.system) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if checking && results.isEmpty {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking BIOS files …").foregroundStyle(.secondary) }
            }
            ForEach(shown) { result in
                BiosStatusRow(result: result, systemName: config.systems.first { $0.id == result.group.system }?.name ?? result.group.system)
            }
            HStack {
                Spacer()
                Button("Check again") { Task { await check() } }.disabled(checking)
            }
        }
        .task(id: LaunchPlanner.biosRoot(config: config)) { await check() }
    }

    private func check() async {
        checking = true
        let config = config
        results = await Task.detached(priority: .utility) { BiosCheck.run(config: config) }.value
        checking = false
    }
}

private struct BiosStatusRow: View {
    let result: BiosCheck.Result
    let systemName: String

    private var symbol: String {
        switch result.status {
        case .verified: return "checkmark.seal.fill"
        case .unknownVersion: return "exclamationmark.triangle.fill"
        case .missing:
            if result.group.required, BiosFallback.replacement(for: result.group.system) != nil { return "checkmark.circle" }
            return result.group.required ? "xmark.circle.fill" : "minus.circle"
        }
    }

    private var color: Color {
        switch result.status {
        case .verified: return .green
        case .unknownVersion: return .orange
        case .missing:
            if result.group.required, BiosFallback.replacement(for: result.group.system) != nil { return .blue }
            return result.group.required ? .red : .secondary
        }
    }

    private var detail: String {
        switch result.status {
        case .verified(let file): return "Verified · " + file
        case .unknownVersion(let file): return "Unknown version · " + file + " (checksum doesn’t match)"
        case .missing:
            let names: String = result.group.options.map(\.file).joined(separator: " or ")
            let what: String = names.isEmpty ? "BIOS files" : names
            if let replacement = BiosFallback.replacement(for: result.group.system) {
                return "Runs without – " + replacement + ". Own dump (" + what + ") improves compatibility"
            }
            return (result.group.required ? "Missing · " : "Optional · ") + what
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(systemName + " – " + result.group.label)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
    }
}
