import AppKit
import Foundation
import Observation
#if canImport(Sparkle)
import Sparkle
#endif

/// RetroSlim updating itself – Sparkle 2 with RetroSlim's own screens instead of Sparkle's windows.
/// Feed: appcast.xml in the newest GitHub release (SUFeedURL in Info.plist), every update signed with the
/// project's EdDSA key (SUPublicEDKey). Sparkle downloads, checks the signature, swaps the app and relaunches.
///
/// With “Update … by themselves” on (the default) a new version downloads quietly and installs when RetroSlim
/// quits – no question, no restart mid-game; the next start shows “What’s new” once, and Settings → Updates keeps
/// “Back to <previous>” (AppRollback). With it off, a scheduled check shows the “New version” card in the main
/// window instead (never while a game runs).
@MainActor @Observable
final class AppUpdater {
    static let shared = AppUpdater()

    struct Offer: Equatable, Identifiable {
        var version: String
        /// Bytes of the download, 0 = unknown
        var size: Int64
        /// Short lines from the release notes
        var notes: [String]
        var informationOnly: Bool
        var infoURL: URL?
        var id: String { version }
    }

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(Offer)
        case downloading(done: Int64, total: Int64)
        case extracting(Double)
        case installing
        /// Downloaded and checked – Sparkle installs it when RetroSlim quits
        case readyOnQuit(String)
        case failed(String)
        /// This copy was built without Sparkle (e.g. a CI build)
        case unavailable
    }

    private(set) var phase: Phase = .idle
    /// A found update waiting to be shown as a card in the main window
    var prompt: Offer?
    private(set) var lastCheck: Date?

    static let checkDailyKey = "updates.checkDaily"
    static let betaKey = "updates.beta"
    static let seenVersionKey = "updates.seenVersion"

    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?" }

    #if canImport(Sparkle)
    @ObservationIgnored private var updater: SPUUpdater?
    @ObservationIgnored private let driver = RetroSlimUserDriver()
    @ObservationIgnored private let delegate = UpdaterDelegate()
    @ObservationIgnored fileprivate var choice: ((SPUUserUpdateChoice) -> Void)?
    @ObservationIgnored fileprivate var cancelDownload: (() -> Void)?
    @ObservationIgnored fileprivate var userInitiated = false
    #endif

    /// Starts Sparkle (once, at app launch). Scheduled checks run daily while “Check every day” is on.
    func start() {
        #if canImport(Sparkle)
        guard updater == nil else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { phase = .unavailable; return }
        UserDefaults.standard.register(defaults: [Self.checkDailyKey: true, Self.betaKey: false])
        driver.owner = self
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: delegate)
        do {
            try updater.start()
            self.updater = updater
            updater.automaticallyChecksForUpdates = UserDefaults.standard.bool(forKey: Self.checkDailyKey)
            updater.updateCheckInterval = 86_400
            syncAutomatic()
            // Running a version newer than the one held back after “Back to …”: nothing is held any more
            if let held = UserDefaults.standard.string(forKey: AppRollback.heldBackKey),
               EmulatorVersion.isNewer(currentVersion, than: held) == true {
                UserDefaults.standard.removeObject(forKey: AppRollback.heldBackKey)
            }
            lastCheck = updater.lastUpdateCheckDate
        } catch {
            phase = .failed("The updater didn’t start: \(error.localizedDescription)")
        }
        #else
        phase = .unavailable
        #endif
    }

    func setCheckDaily(_ on: Bool) {
        #if canImport(Sparkle)
        updater?.automaticallyChecksForUpdates = on
        #endif
        syncAutomatic()
    }

    /// Quiet updates: daily checks on and “Update … by themselves” on.
    static var quiet: Bool {
        UserDefaults.standard.bool(forKey: checkDailyKey) && UserDefaults.standard.bool(forKey: UpdateCenter.autoKey)
    }

    /// Sparkle downloads by itself and installs on quit – or asks first (card A).
    func syncAutomatic() {
        #if canImport(Sparkle)
        UserDefaults.standard.register(defaults: [UpdateCenter.autoKey: true])
        updater?.automaticallyDownloadsUpdates = Self.quiet
        #endif
    }

    /// The version “Back to …” brings, if there is one
    var previous: AppRollback.Kept? { AppRollback.available(current: currentVersion) }

    /// Held after going back – waits for “Check now”
    var heldBack: String? { UserDefaults.standard.string(forKey: AppRollback.heldBackKey) }

    func goBack() {
        do { try AppRollback.goBack(current: currentVersion) } catch { phase = .failed(EmulatorInstaller.describe(error)) }
    }

    /// Settings → Updates “Check now”: shows the result in the card, never a window.
    func checkNow() {
        #if canImport(Sparkle)
        guard let updater, !updater.sessionInProgress else { return }
        userInitiated = true
        phase = .checking
        updater.checkForUpdates()
        #endif
    }

    /// “Update & restart”
    func install() {
        #if canImport(Sparkle)
        prompt = nil
        if let choice {
            self.choice = nil
            choice(.install)
        } else if let updater, !updater.sessionInProgress {
            // The card in Settings after a dismissed offer: ask Sparkle again, it resumes right where it was
            userInitiated = true
            installWhenFound = true
            updater.checkForUpdates()
        }
        #endif
    }

    /// “Later”: the offer stays in Settings; Sparkle reminds again at the next scheduled check.
    func later() {
        prompt = nil
        #if canImport(Sparkle)
        if let choice { self.choice = nil; choice(.dismiss) }
        #endif
    }

    /// “Skip this one”: this version is never offered on its own again (Check now still finds it).
    func skip() {
        prompt = nil
        #if canImport(Sparkle)
        if let choice { self.choice = nil; choice(.skip) }
        #endif
        phase = .upToDate
    }

    func cancel() {
        #if canImport(Sparkle)
        cancelDownload?()
        cancelDownload = nil
        #endif
        phase = .idle
    }

    // MARK: What's new (once after an update)

    /// The “What’s new” entry for this version, if it wasn't shown yet. A first install shows nothing
    /// (the setup assistant greets instead); only an update to a newer version does.
    func pendingWhatsNew() -> WhatsNew? {
        let defaults = UserDefaults.standard
        let seen = defaults.string(forKey: Self.seenVersionKey)
        guard seen != currentVersion else { return nil }
        defaults.set(currentVersion, forKey: Self.seenVersionKey)
        if let seen {
            guard EmulatorVersion.isNewer(currentVersion, than: seen) == true else { return nil }
        } else if !Self.usedBefore {
            return nil   // a fresh install: nothing is “new” yet
        }
        return WhatsNew.entry(for: currentVersion)
    }

    /// Versions before 6.21 didn't remember what they showed: a config older than this start means an update, not a first start.
    private static var usedBefore: Bool {
        let config = AppPaths.support.appendingPathComponent("config.json").path
        guard let created = (try? FileManager.default.attributesOfItem(atPath: config))?[.creationDate] as? Date else { return false }
        return Date().timeIntervalSince(created) > 3600
    }

    #if canImport(Sparkle)
    @ObservationIgnored fileprivate var installWhenFound = false

    fileprivate func found(_ offer: Offer, reply: @escaping (SPUUserUpdateChoice) -> Void, userInitiated: Bool) {
        choice = reply
        phase = .available(offer)
        if userInitiated { UserDefaults.standard.removeObject(forKey: AppRollback.heldBackKey) }   // by hand = wanted
        lastCheck = Date()
        if installWhenFound && !offer.informationOnly {
            installWhenFound = false
            install()
        } else if !userInitiated {
            prompt = offer
        }
        self.userInitiated = false
    }

    fileprivate func notFound() {
        lastCheck = Date()
        phase = .upToDate
        userInitiated = false
        installWhenFound = false
    }

    fileprivate func failed(_ error: Error) {
        lastCheck = Date()
        installWhenFound = false
        if (error as NSError).domain == UpdaterDelegate.heldDomain { phase = .idle; userInitiated = false; return }
        // A scheduled check that couldn't reach the server stays quiet; the card shows it in Settings only
        let text = (error as NSError).domain == NSURLErrorDomain || (error as NSError).code == 2001
            ? "Couldn’t reach the update server. Check your connection and try again."
            : error.localizedDescription
        phase = .failed(text)
        userInitiated = false
    }

    fileprivate func progress(_ phase: Phase) { self.phase = phase }

    fileprivate func readyOnQuit(_ version: String) {
        lastCheck = Date()
        prompt = nil
        phase = .readyOnQuit(version)
    }
    #endif
}

#if canImport(Sparkle)
/// Sparkle talks to this instead of showing its own windows; everything lands in `AppUpdater`.
@MainActor
private final class RetroSlimUserDriver: NSObject, SPUUserDriver {
    weak var owner: AppUpdater?
    private var expected: Int64 = 0
    private var received: Int64 = 0

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        // Settings → Updates has the switch; asking in a window on first launch would be one dialog too many
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: UserDefaults.standard.bool(forKey: AppUpdater.checkDailyKey),
                                         sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        owner?.progress(.checking)
    }

    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let offer = AppUpdater.Offer(version: appcastItem.displayVersionString,
                                     size: Int64(appcastItem.contentLength),
                                     notes: ReleaseNotes.lines(appcastItem.itemDescription ?? ""),
                                     informationOnly: appcastItem.isInformationOnlyUpdate,
                                     infoURL: appcastItem.infoURL)
        owner?.found(offer, reply: reply, userInitiated: state.userInitiated)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        owner?.notFound()
        acknowledgement()
    }

    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        owner?.failed(error)
        acknowledgement()
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        expected = 0
        received = 0
        owner?.cancelDownload = cancellation
        owner?.progress(.downloading(done: 0, total: 0))
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        expected = Int64(expectedContentLength)
        owner?.progress(.downloading(done: received, total: expected))
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        received += Int64(length)
        owner?.progress(.downloading(done: received, total: expected))
    }

    func showDownloadDidStartExtractingUpdate() {
        owner?.cancelDownload = nil
        owner?.progress(.extracting(0))
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        owner?.progress(.extracting(progress))
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        // The user already said “Update & restart” – no second question
        owner?.progress(.installing)
        BackgroundWriter.flush()
        reply(.install)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        owner?.progress(.installing)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        acknowledgement()
    }

    func showUpdateInFocus() {}

    func dismissUpdateInstallation() {
        guard let owner else { return }
        owner.cancelDownload = nil
        switch owner.phase {
        case .downloading, .extracting, .checking: owner.progress(.idle)
        default: break
        }
    }
}

private final class UpdaterDelegate: NSObject, SPUUpdaterDelegate {
    static let heldDomain = "RetroSlim.heldBack"

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        UserDefaults.standard.bool(forKey: AppUpdater.betaKey) ? ["beta"] : []
    }

    /// Test runs only: RETROSLIM_FEED_URL points Sparkle at a local appcast (whole flow without a GitHub release).
    func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment["RETROSLIM_FEED_URL"]
    }

    /// After “Back to …” the newer version isn't installed by itself again – only by hand (Check now).
    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate updateItem: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        guard updateCheck == .updatesInBackground,
              AppRollback.holds(updateItem.displayVersionString, held: UserDefaults.standard.string(forKey: AppRollback.heldBackKey))
        else { return }
        throw NSError(domain: Self.heldDomain, code: 1)
    }

    /// Downloaded quietly: keep the running version for “Back to …” now, while there's time.
    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        Task.detached(priority: .utility) { AppRollback.keep(version: version) }
    }

    /// Right before Sparkle swaps the app (also after “Update & restart”) – a no-op when the copy exists already.
    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        AppRollback.keep(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
    }

    /// Quiet mode: Sparkle installs at quit – the Settings card says so (and offers “Restart now”).
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        Task { @MainActor in AppUpdater.shared.readyOnQuit(version) }
        return false
    }
}
#endif

/// Release notes as short lines: list items of the appcast's HTML (<li>), else non-empty text lines.
enum ReleaseNotes {
    nonisolated static func lines(_ html: String) -> [String] {
        var items = EmulatorInstaller.matches(#"(?s)<li[^>]*>(.*?)</li>"#, in: html, group: 1)
        if items.isEmpty { items = html.components(separatedBy: .newlines) }
        return items.map(plain).filter { !$0.isEmpty }
    }

    nonisolated static func plain(_ text: String) -> String {
        var out = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "’"), ("&nbsp;", " ")] {
            out = out.replacingOccurrences(of: entity, with: char)
        }
        out = out.replacingOccurrences(of: #"^\s*[-•*]\s*"#, with: "", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// “What’s new” after an update – one entry per version in the updatable catalog `whats-new`.
struct WhatsNew: Decodable, Equatable, Identifiable {
    struct Item: Decodable, Equatable {
        var symbol: String
        var title: String
        var text: String
    }
    var version: String
    var headline: String
    var items: [Item]
    var id: String { version }

    static func entry(for version: String) -> WhatsNew? {
        let all = CatalogStore.load("whats-new", as: [WhatsNew].self) ?? []
        return all.first { EmulatorVersion.display($0.version) == EmulatorVersion.display(version) }
    }
}
