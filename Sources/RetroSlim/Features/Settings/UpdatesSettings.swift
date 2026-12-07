import AppKit
import SwiftUI

/// Settings → Updates: one place for everything that can get newer – RetroSlim itself, emulators, RetroArch cores,
/// the app's lists. Style draft “Updates” (A + C): a calm log that works itself off.
struct UpdatesSettings: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(EmulatorLauncher.self) private var launcher
    @Environment(NewsService.self) private var news
    @Environment(HomebrewService.self) private var homebrew
    private var center: UpdateCenter { UpdateCenter.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                AppUpdateHero()
                if let blocked = center.blocked(gameRunning: launcher.running != nil) {
                    Label(blocked, systemImage: "gamecontroller.fill")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                EmulatorUpdatesGroup()
                CoreUpdatesGroup()
                DataUpdatesGroup()
                AutomaticGroup()
                footer
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
        }
        .task {
            // Look once when the tab opens (if the last look is older than an hour)
            if center.lastCheck.map({ Date().timeIntervalSince($0) > 3600 }) ?? true || center.emulators.isEmpty {
                await center.check(config: store.config)
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lastCheckedText).font(.system(size: 12.5)).foregroundStyle(.secondary)
                if center.checking {
                    Text("Looking around …").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button("Check now") {
                AppUpdater.shared.checkNow()
                Task { await center.check(config: store.config) }
            }
            .controlSize(.large)
            .disabled(center.checking)
            Button(everythingTitle) { updateEverything() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(center.updateCount == 0 || installer.isBusy || blocked)
        }
        .padding(.top, 4)
    }

    private var blocked: Bool { center.blocked(gameRunning: launcher.running != nil) != nil }

    private var everythingTitle: String {
        center.updateCount == 0 ? "Everything’s current" : "Update everything"
    }

    private var lastCheckedText: String {
        guard let date = center.lastCheck else { return "Not checked yet" }
        return "Last checked: " + UpdateFormat.relative(date)
    }

    private func updateEverything() {
        let keys = center.emulatorsWithUpdates.filter { key in
            store.config.emulators[key].map { EmulatorUpdates.blocker(for: key, path: $0.path) == nil } ?? false
        }
        let cores = !center.outdatedCores.isEmpty
        Task { await center.installCatalogs(config: store.config) }
        if !keys.isEmpty {
            installer.startUpdate(keys: keys, store: store) {
                await center.check(config: store.config)
                if cores { center.updateCores(store: store, installer: installer) }
            }
        } else if cores {
            center.updateCores(store: store, installer: installer)
        }
    }
}

// MARK: - App

/// The top card: RetroSlim itself.
private struct AppUpdateHero: View {
    private var updater: AppUpdater { AppUpdater.shared }
    @Environment(EmulatorLauncher.self) private var launcher
    @State private var notesOpen = true
    @State private var confirmBack = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                AppIconTile(size: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18, weight: .bold)).tracking(-0.2)
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                action
            }
            if case .available(let offer) = updater.phase, !offer.notes.isEmpty {
                DisclosureGroup(isExpanded: $notesOpen) {
                    NotesList(notes: offer.notes).padding(.top, 8)
                } label: {
                    Text("What’s new").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                }
                .padding(.leading, 76)
            }
            UpdateProgressLine().padding(.leading, 76)
            if let previous = updater.previous, !busy {
                HStack(spacing: 6) {
                    Text("Not feeling \(updater.currentVersion)?").foregroundStyle(.secondary)
                    Button("Back to \(previous.version)") { confirmBack = true }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                        .disabled(launcher.running != nil)
                        .help(launcher.running != nil ? "Finish your game first." : "RetroSlim restarts on \(previous.version).")
                }
                .font(.system(size: 12.5))
                .padding(.leading, 76)
                .confirmationDialog("Back to RetroSlim \(previous.version)?", isPresented: $confirmBack) {
                    Button("Go back & restart") { updater.goBack() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Your games and settings stay put. \(updater.currentVersion) waits until you update by hand.")
                }
            }
        }
        .padding(18)
        .background(UpdateStyle.heroFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
    }

    private var busy: Bool {
        switch updater.phase {
        case .checking, .downloading, .extracting, .installing: return true
        default: return false
        }
    }

    private var title: String {
        switch updater.phase {
        case .available(let offer): return "RetroSlim \(offer.version) is here"
        case .readyOnQuit(let version): return "RetroSlim \(version) is ready"
        case .checking: return "Looking for a newer RetroSlim …"
        case .downloading, .extracting: return "Getting the new RetroSlim …"
        case .installing: return "Installing …"
        case .failed: return "RetroSlim \(updater.currentVersion)"
        case .unavailable: return "RetroSlim \(updater.currentVersion)"
        case .idle, .upToDate: return "RetroSlim \(updater.currentVersion)"
        }
    }

    private var subtitle: String {
        switch updater.phase {
        case .available(let offer):
            let size = offer.size > 0 ? " · \(Bytes.text(offer.size))" : ""
            return "You have \(updater.currentVersion)\(size). Your games and settings stay put."
        case .upToDate: return "You’re on the newest version. Nothing to do but play."
        case .checking: return "One moment."
        case .downloading, .extracting: return "Keep playing if you like – it restarts only when it’s ready."
        case .installing: return "RetroSlim restarts in a moment."
        case .readyOnQuit: return "It moves in when you quit RetroSlim – or right now, if you can’t wait."
        case .failed(let text): return text
        case .unavailable: return "This copy was built without the updater. New versions are on GitHub."
        case .idle:
            if let held = updater.heldBack { return "You went back – \(held) waits until you update by hand." }
            return updater.lastCheck == nil ? "Checks once a day by itself." : "Checked \(UpdateFormat.relative(updater.lastCheck ?? Date()))."
        }
    }

    @ViewBuilder private var action: some View {
        switch updater.phase {
        case .available(let offer):
            if offer.informationOnly, let url = offer.infoURL {
                Button("Open download page") { NSWorkspace.shared.open(url) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Button("Update & restart") { updater.install() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            }
        case .readyOnQuit:
            Button("Restart now") { updater.install() }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(launcher.running != nil)
        case .downloading:
            Button("Cancel") { updater.cancel() }.controlSize(.large)
        case .checking, .extracting, .installing:
            ProgressView().controlSize(.small)
        case .failed:
            Button("Try again") { updater.checkNow() }.controlSize(.large)
        case .unavailable:
            Button("Open releases") {
                if let url = URL(string: "https://github.com/fitouriclaude/retroslim/releases") { NSWorkspace.shared.open(url) }
            }
            .controlSize(.large)
        case .idle where updater.heldBack != nil:
            Button("Get \(updater.heldBack ?? "")") { updater.checkNow() }.controlSize(.large)
        case .idle, .upToDate:
            Label("Up to date", systemImage: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(UpdateStyle.ok)
        }
    }
}

// MARK: - Emulators

private struct EmulatorUpdatesGroup: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(EmulatorLauncher.self) private var launcher
    private var center: UpdateCenter { UpdateCenter.shared }

    var body: some View {
        let keys = center.updatableEmulators(store.config)
        let pending = center.emulatorsWithUpdates
        VStack(alignment: .leading, spacing: 8) {
            UpdateGroupHeader(title: "Emulators", detail: detail(keys.count, pending.count)) {
                if !pending.isEmpty {   // nothing to do → no button shouting about it
                    Button("Update all") { center.updateEmulators(pending, store: store, installer: installer) }
                        .buttonStyle(.borderedProminent)
                        .disabled(installer.isBusy || launcher.running != nil && notWhilePlaying)
                }
            }
            UpdateRows {
                if keys.isEmpty {
                    UpdateEmptyRow(text: "No emulators yet. Settings → Emulators sets them up when a game needs one.")
                }
                ForEach(Array(keys.enumerated()), id: \.element) { index, key in
                    if index > 0 { Divider() }
                    EmulatorUpdateRow(key: key)
                }
            }
        }
    }

    private var notWhilePlaying: Bool { UserDefaults.standard.bool(forKey: UpdateCenter.notWhilePlayingKey) }

    private func detail(_ count: Int, _ pending: Int) -> String {
        if center.checking && center.emulators.isEmpty { return "checking …" }
        if pending > 0 { return pending == 1 ? "1 update" : "\(pending) updates" }
        return count == 0 ? "" : "all current"
    }
}

private struct EmulatorUpdateRow: View {
    let key: String
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(EmulatorLauncher.self) private var launcher
    private var center: UpdateCenter { UpdateCenter.shared }

    var body: some View {
        let emu = store.config.emulators[key]
        let status = center.emulators[key]
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(emu?.name ?? key).font(.system(size: 13.5, weight: .medium))
                Text(note ?? systems).font(.system(size: 12)).foregroundStyle(noteColor).lineLimit(1)
            }
            Spacer(minLength: 10)
            UpdateVersionText(installed: emu.flatMap { EmulatorHistory.version(ofApp: $0.path) } ?? status?.installed,
                              latest: status?.newer == true ? status?.latest?.version : nil)
            trailing(status)
                .frame(minWidth: 110, alignment: .trailing)
            EmulatorMoreMenu(key: key)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private func trailing(_ status: UpdateCenter.EmulatorStatus?) -> some View {
        if case .working = installer.state(key) {
            ProgressView(value: installer.progress ?? 0).progressViewStyle(.linear).frame(width: 96)
        } else if status?.newer == true {
            Button(sized("Update", installer.size(emulator: key, store: store))) {
                center.updateEmulators([key], store: store, installer: installer)
            }
            .buttonStyle(.borderedProminent)
            .disabled(installer.isBusy || center.blocked(gameRunning: launcher.running != nil) != nil)
        } else if status?.newer == false {
            UpdateOK(text: "Up to date")
        } else if let status, status.error != nil {
            Text("Couldn’t check").font(.system(size: 12.5)).foregroundStyle(.secondary).help(status.error ?? "")
        } else if let status, status.latest != nil, status.latest?.version == nil {
            Text("Rolling build").font(.system(size: 12.5)).foregroundStyle(.secondary)
                .help("This emulator ships nightly builds without version numbers – Repair fetches the newest.")
        } else if let latest = status?.latest?.version {
            Text("Newest: \(latest)").font(.system(size: 12.5)).foregroundStyle(.secondary)
                .help("The numbering differs from the app's own – compare yourself, or Repair for the newest.")
        } else {
            Text("–").foregroundStyle(.tertiary)
        }
    }

    /// Result of the last action in place of the systems line
    private var note: String? {
        switch installer.state(key) {
        case .working(let text), .done(let text), .failed(let text): return text
        case .idle: return nil
        }
    }

    private var noteColor: Color {
        switch installer.state(key) {
        case .done: return UpdateStyle.ok
        case .failed: return .orange
        default: return .secondary
        }
    }

    private var systems: String {
        let names = store.config.systems.filter { $0.enabled && $0.emulator == key }.map(\.name)
        guard !names.isEmpty else { return "Standby" }
        return names.count > 3 ? names.prefix(3).joined(separator: ", ") + " …" : names.joined(separator: ", ")
    }

    private func sized(_ title: String, _ bytes: Int64?) -> String {
        bytes.map { "\(title) · \(Bytes.text($0))" } ?? title
    }
}

/// ⋯ next to an emulator: one step back, a clean copy, the app in Finder. Also used in Settings → Emulators.
struct EmulatorMoreMenu: View {
    let key: String
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(EmulatorLauncher.self) private var launcher

    var body: some View {
        let previous = EmulatorRollback.record(key)
        let installed = store.config.emulators[key].map { LaunchPlanner.executable(inApp: $0.path) != nil } ?? false
        Menu {
            if let previous {
                Button("Previous version" + (previous.version.map { " (\(EmulatorVersion.display($0)))" } ?? "")) {
                    installer.startRollback(key: key, store: store)
                }
            } else {
                Button("Previous version") {}.disabled(true)
                Text("Kept automatically with the next update")
            }
            Button("Repair") { installer.startRepair(key: key, store: store) }
                .disabled(store.config.emulators[key]?.install == nil)
            Divider()
            Button("Show in Finder") {
                if let path = store.config.emulators[key]?.path {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path.expandingTilde)])
                }
            }
            .disabled(!installed)
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 15))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(installer.isBusy || launcher.running != nil)
        .help("Previous version, repair")
    }
}

// MARK: - Cores

private struct CoreUpdatesGroup: View {
    @Environment(ConfigStore.self) private var store
    @Environment(EmulatorInstaller.self) private var installer
    @Environment(EmulatorLauncher.self) private var launcher
    private var center: UpdateCenter { UpdateCenter.shared }

    var body: some View {
        if center.coreCount > 0 {
            let outdated = center.outdatedCores
            VStack(alignment: .leading, spacing: 8) {
                UpdateGroupHeader(title: "RetroArch cores", detail: detail) {
                    if !outdated.isEmpty {
                        Button("Update all") { center.updateCores(store: store, installer: installer) }
                            .buttonStyle(.borderedProminent)
                            .disabled(installer.isBusy || center.blocked(gameRunning: launcher.running != nil) != nil)
                    }
                }
                UpdateRows {
                    if outdated.isEmpty {
                        HStack {
                            Text(center.coreError ?? "All cores are fresh. Nightly crumbs get bundled – a core updates once it’s a month behind.").font(.system(size: 13))
                                .foregroundStyle(center.coreError == nil ? Color.primary : Color.orange)
                            Spacer()
                            if center.coreError == nil { UpdateOK(text: "Up to date") }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)
                    }
                    ForEach(Array(outdated.prefix(6).enumerated()), id: \.element) { index, core in
                        if index > 0 { Divider() }
                        coreRow(core)
                    }
                    if outdated.count > 6 {
                        Divider()
                        Text("and \(outdated.count - 6) more").font(.system(size: 12.5)).foregroundStyle(.secondary)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                    }
                    if case .working(let text) = installer.state("cores") {
                        Divider()
                        HStack {
                            Text(text).font(.system(size: 12.5)).foregroundStyle(.secondary)
                            Spacer()
                            ProgressView(value: installer.progress ?? 0).progressViewStyle(.linear).frame(width: 96)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                    }
                }
            }
        }
    }

    private var detail: String {
        let count = center.outdatedCores.count
        return count == 0 ? "\(center.coreCount) installed" : "\(count) of \(center.coreCount) have newer builds"
    }

    private func coreRow(_ core: String) -> some View {
        let systems = store.config.systems.filter { $0.core == core }.map(\.name)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(systems.isEmpty ? core : systems.joined(separator: ", ")).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                Text(systems.isEmpty ? "Core" : "Core · \(core)").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text("Newer build").font(.system(size: 12.5)).foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

// MARK: - Data

private struct DataUpdatesGroup: View {
    @Environment(ConfigStore.self) private var store
    @Environment(NewsService.self) private var news
    @Environment(HomebrewService.self) private var homebrew
    private var center: UpdateCenter { UpdateCenter.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpdateGroupHeader(title: "Lists & news", detail: "refreshed in the background") {
                Button(busy ? "Refreshing …" : "Refresh now") {
                    Task { await center.refreshData(store: store, news: news, homebrew: homebrew) }
                }
                .disabled(busy)
            }
            UpdateRows {
                DataRow(title: "Retronews", detail: "\(store.config.news.map { NewsService.feeds($0).count } ?? 0) sources",
                        state: news.isLoading ? "loading …" : news.lastUpdate.map { "updated " + UpdateFormat.relative($0) })
                Divider()
                DataRow(title: "Free games", detail: "\(homebrew.games.count) homebrew games",
                        state: homebrew.isLoading ? "loading …" : homebrew.lastUpdate.map { "updated " + UpdateFormat.relative($0) })
                Divider()
                DataRow(title: "Top 100, shaders & picks", detail: listsDetail, state: listsState, highlight: !center.newerCatalogs.isEmpty)
            }
        }
    }

    private var busy: Bool { center.refreshingData || news.isLoading || homebrew.isLoading }

    private var listsDetail: String {
        let infos = CatalogStore.list()
        let own = infos.filter { $0.source == .updated }.count
        return own == 0 ? "\(infos.count) lists, as shipped" : "\(infos.count) lists, \(own) updated"
    }

    private var listsState: String? {
        if !center.catalogsWaiting.isEmpty { return "new lists ready – used from the next start" }
        if !center.newerCatalogs.isEmpty { return center.newerCatalogs.count == 1 ? "1 newer list" : "\(center.newerCatalogs.count) newer lists" }
        if let error = center.catalogError { return error }
        return center.lastCheck == nil ? nil : "current"
    }
}

private struct DataRow: View {
    let title: String
    let detail: String
    let state: String?
    var highlight = false

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .medium))
                Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            if let state {
                Text(state).font(.system(size: 12.5).monospacedDigit()).foregroundStyle(highlight ? Theme.accent : .secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

// MARK: - Automatic

private struct AutomaticGroup: View {
    @AppStorage(AppUpdater.checkDailyKey) private var checkDaily = true
    @AppStorage(UpdateCenter.autoKey) private var auto = true
    @AppStorage(UpdateCenter.notWhilePlayingKey) private var notWhilePlaying = true
    @AppStorage(AppUpdater.betaKey) private var beta = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            UpdateGroupHeader(title: "Automatic", detail: "") { EmptyView() }
            UpdateRows {
                toggle("Check for updates every day", $checkDaily)
                Divider()
                toggle("Update everything by itself", $auto,
                       help: "RetroSlim moves in new versions when you quit; emulators, cores and lists in between. The version before stays – one click brings it back.")
                Divider()
                toggle("Never update while a game is running", $notWhilePlaying)
                Divider()
                toggle("Try beta versions of RetroSlim (brave souls only)", $beta)
            }
        }
        .onChange(of: checkDaily) { _, on in AppUpdater.shared.setCheckDaily(on) }
        .onChange(of: auto) { AppUpdater.shared.syncAutomatic() }
    }

    private func toggle(_ title: String, _ value: Binding<Bool>, help: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5))
                if let help { Text(help).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
            Spacer()
            Toggle("", isOn: value).toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

// MARK: - Building blocks

private struct UpdateGroupHeader<Trailing: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.system(size: 15, weight: .semibold))
            if !detail.isEmpty { Text(detail).font(.system(size: 12.5)).foregroundStyle(.secondary) }
            Spacer()
            trailing
        }
        .frame(minHeight: 24)   // same rhythm with or without a button
    }
}

private struct UpdateRows<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(UpdateStyle.rowFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(UpdateStyle.rowStroke, lineWidth: 1))
    }
}

private struct UpdateEmptyRow: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

/// “1.22.1 → 1.22.2” (the new one bold) or just the installed version.
private struct UpdateVersionText: View {
    let installed: String?
    let latest: String?

    var body: some View {
        if let latest {
            (Text(installed.map(EmulatorVersion.display) ?? "?") + Text("  →  ") + Text(EmulatorVersion.display(latest)).bold())
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)
        } else if let installed {
            Text(EmulatorVersion.display(installed))
                .font(.system(size: 12.5).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct UpdateOK: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "checkmark")
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(UpdateStyle.ok)
    }
}

enum UpdateStyle {
    static let ok: Color = Color(red: 0.20, green: 0.68, blue: 0.42)
    static let rowFill: Color = Color.primary.opacity(0.035)
    static let rowStroke: Color = Color.primary.opacity(0.08)
    static var heroFill: LinearGradient {
        LinearGradient(colors: [Theme.accent.opacity(0.20), Theme.accent.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

enum UpdateFormat {
    /// “today, 21:40” · “yesterday, 09:12” · “3 days ago”
    static func relative(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if Date().timeIntervalSince(date) < 90 { return "just now" }
        if calendar.isDateInToday(date) { return "today, \(time)" }
        if calendar.isDateInYesterday(date) { return "yesterday, \(time)" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
        return days < 7 ? "\(days) days ago" : date.formatted(date: .abbreviated, time: .omitted)
    }
}
