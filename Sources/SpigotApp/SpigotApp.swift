import Foundation
import SpigotKit
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// The Spigot safety-orange accent (the kit Accents/Orange value).
    static let spigotOrange = Color(hex: 0xFF5A1F)
}

enum SidebarSection: String, CaseIterable, Identifiable {
    case search
    case installed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: "Search"
        case .installed: "Installed"
        }
    }

    var systemImage: String {
        switch self {
        case .search: "magnifyingglass"
        case .installed: "arrow.down.circle"
        }
    }
}

enum TaskKind: String {
    case install
    case remove
}

enum TaskStatus: Equatable {
    case queued
    case running
    case finished
    case failed(String)
    case cancelled
}

struct ActivityTask: Identifiable {
    let id: UUID
    let kind: TaskKind
    var token: String
    var friendlyName: String
    var stageText: String
    var fraction: Double?
    var cancellable: Bool
    var status: TaskStatus = .running
}


enum InstallStage: Int, Comparable {
    case downloading
    case checking
    case extracting
    case installing

    static func < (lhs: InstallStage, rhs: InstallStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Weak, nonisolated box for the (MainActor-isolated) model, so the
/// reporter's @Sendable closure can capture it without data-race risk.
final class WeakModelBox: @unchecked Sendable {
    weak var model: AppModel?
}

/// Progress sink for installs/removals: forwards the library's messages
/// to the model, which maps them onto GUI stages.
final class GUIReporter: SpigotKit.ProgressReporting, @unchecked Sendable {
    private let lock = NSLock()
    private var message = ""
    private var progressText: String?
    private var flushScheduled = false
    var onUpdate: (@Sendable (_ message: String, _ progressText: String?) -> Void)?

    func setMessage(_ message: String) {
        lock.lock()
        self.message = message
        lock.unlock()
        scheduleFlush()
    }

    func setProgressText(_ progressText: String?) {
        lock.lock()
        self.progressText = progressText
        lock.unlock()
        scheduleFlush()
    }

    /// Coalesces bursts of download callbacks into at most one pending
    /// main-queue delivery, so a fast download can't flood the main
    /// actor with thousands of unstructured tasks.
    private func scheduleFlush() {
        lock.lock()
        if flushScheduled {
            lock.unlock()
            return
        }
        flushScheduled = true
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            lock.lock()
            let message = self.message
            let progress = self.progressText
            flushScheduled = false
            lock.unlock()
            onUpdate?(message, progress)
        }
    }

    func renderNow() {}
    func pause() {}
    func resume() {}
}

@MainActor
final class AppModel: ObservableObject {
    let api = BrewAPI()
    let cache = CachePaths.fromEnvironment()

    @Published var section: SidebarSection = .search

    // Search state
    @Published var query = ""
    @Published var results: [CaskSearchEntry] = []
    @Published var isLoadingEntries = false
    @Published var searchError: String?
    private var allEntries: [CaskSearchEntry]?

    // Detail state (Search section)
    @Published var selectedToken: String?
    @Published var detail: Cask?
    @Published var detailLoading = false
    @Published var detailError: String?

    // Installed state (registry-backed)
    @Published var installed: [InstalledCaskRecord] = []
    @Published var selectedInstalledToken: String?
    @Published var installedDetail: Cask?
    @Published var cacheBytes: Int64 = 0

    // Install / remove progress
    @Published var installingToken: String?
    @Published var installStage: InstallStage?
    @Published var downloadFraction: Double?
    @Published var installError: String?
    @Published var removingToken: String?
    @Published var tasks: [ActivityTask] = []
    @Published var installQueue: [Cask] = []

    private var cancellation: CancellationFlag?
    private var installTask: Task<Void, Never>?
    private var activeInstallTaskID: UUID?
    private var activeRemoveTaskID: UUID?

    var isInstalling: Bool { installTask != nil }

    func isActiveTask(_ token: String) -> Bool {
        installingToken == token || removingToken == token || installQueue.contains { $0.token == token }
    }

    func isRemoving(_ token: String) -> Bool { removingToken == token }

    init() {
        loadInstalled()
        Task { await refreshCacheSize() }
    }

    // MARK: - Installed registry

    func loadInstalled() {
        installed = InstalledStore.load(cache: cache)
        if let selectedInstalledToken,
           !installed.contains(where: { $0.token == selectedInstalledToken }) {
            self.selectedInstalledToken = installed.first?.token
        } else if selectedInstalledToken == nil {
            selectedInstalledToken = installed.first?.token
        }
    }

    func isInstalled(_ token: String) -> Bool {
        installed.contains { $0.token == token }
    }

    func installedRecord(_ token: String) -> InstalledCaskRecord? {
        installed.first { $0.token == token }
    }

    func refreshCacheSize() async {
        let path = cache.cacheDirectory
        cacheBytes = await Task.detached(priority: .utility) {
            Self.directorySize(atPath: path)
        }.value
    }

    nonisolated static func directorySize(atPath path: String) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: path) else { return 0 }
        var total: Int64 = 0
        for case let file as String in enumerator {
            let full = (path as NSString).appendingPathComponent(file)
            if let size = try? fm.attributesOfItem(atPath: full)[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }

    func cleanCache() async {
        let cache = self.cache
        _ = await Task.detached(priority: .utility) { runClean(cache: cache) }.value
        await refreshCacheSize()
    }

    // MARK: - Search

    func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            searchError = nil
            return
        }
        if allEntries == nil {
            isLoadingEntries = true
            defer { isLoadingEntries = false }
            do {
                allEntries = try await api.fetchCaskSearchEntries()
            } catch let error as SpigotError {
                searchError = Self.message(for: error)
                return
            } catch {
                searchError = "\(error)"
                return
            }
        }
        guard let allEntries else { return }
        do {
            let regex = try compileSearchRegex(trimmed)
            results = allEntries.filter { tokenMatches(regex, token: $0.token) }
            searchError = nil
            if let selectedToken, !results.contains(where: { $0.token == selectedToken }) {
                self.selectedToken = nil
            }
            if selectedToken == nil {
                selectedToken = results.first?.token
            }
        } catch let error as SpigotError {
            searchError = Self.message(for: error)
            results = []
        } catch {
            searchError = "\(error)"
            results = []
        }
    }

    func loadDetail(token: String) async {
        detailLoading = true
        detailError = nil
        defer { detailLoading = false }
        do {
            detail = try await api.fetchCask(token)
        } catch let error as SpigotError {
            detail = nil
            detailError = Self.message(for: error)
        } catch {
            detail = nil
            detailError = "\(error)"
        }
    }

    func loadInstalledDetail(token: String) async {
        // Best effort: the registry record alone is enough to render the
        // basics; a fresh fetch adds homepage/artifacts when online.
        installedDetail = try? await api.fetchCask(token)
    }

    // MARK: - Install / remove

    func install(_ cask: Cask) {
        guard !isInstalled(cask.token),
              installingToken != cask.token,
              !installQueue.contains(where: { $0.token == cask.token }) else { return }
        if installTask != nil {
            installQueue.append(cask)
            tasks.append(ActivityTask(
                id: UUID(), kind: .install, token: cask.token,
                friendlyName: cask.name.first ?? cask.token,
                stageText: "Queued", fraction: nil, cancellable: true, status: .queued
            ))
            return
        }
        startInstall(cask)
    }

    private func startInstall(_ cask: Cask) {
        let flag = CancellationFlag()
        cancellation = flag
        installingToken = cask.token
        installStage = .downloading
        downloadFraction = 0
        installError = nil

        let taskID = UUID()
        activeInstallTaskID = taskID
        let title = cask.name.first ?? cask.token
        tasks.append(ActivityTask(
            id: taskID, kind: .install, token: cask.token, friendlyName: title,
            stageText: "Downloading", fraction: 0, cancellable: true, status: .running
        ))

        let reporter = GUIReporter()
        let box = WeakModelBox()
        box.model = self
        reporter.onUpdate = { message, progressText in
            // GUIReporter delivers on the main queue and coalesces bursts;
            // hop formally to the main actor to touch the model.
            Task { @MainActor in
                box.model?.applySpinner(message: message, progressText: progressText)
                box.model?.updateTask(
                    id: taskID,
                    AppModel.taskStageText(from: message),
                    fraction: box.model?.downloadFraction
                )
            }
        }

        // Detached: runInstall blocks on subprocesses (waitUntilExit),
        // hashing and file copies. AppModel is MainActor-isolated, so a
        // plain Task here would inherit the main actor and freeze the UI
        // while starving the reporter's main-queue callbacks. Capture
        // Sendable locals only; hop back solely to finish.
        let api = self.api
        let cache = self.cache
        installTask = Task.detached(priority: .utility) {
            var errorMessage: String?
            do {
                _ = try await runInstall(
                    name: cask.token,
                    api: api,
                    cache: cache,
                    reporter: reporter,
                    cancellation: flag
                )
            } catch let error as SpigotError {
                errorMessage = flag.isCancelled ? nil : AppModel.message(for: error)
            } catch {
                errorMessage = flag.isCancelled ? nil : "\(error)"
            }
            let cancelled = flag.isCancelled
            await MainActor.run { [weak self] in
                // Strong capture of the box's model is unnecessary: the
                // model outlives the app's window, and box is retained by
                // this closure. If the model is gone, finishing is moot.
                box.model?.installDidFinish(
                    id: taskID,
                    errorMessage: errorMessage,
                    wasCancelled: cancelled
                )

            }
        }
    }

    /// Runs on the main actor after a detached install finishes.
    /// Completion is driven by the task's exit here — never by reporter
    /// callbacks — so a dropped/coalesced callback can't strand a task.
    private func installDidFinish(id: UUID, errorMessage: String?, wasCancelled: Bool) {
        loadInstalled()
        completeTask(id: id, errorMessage: errorMessage, wasCancelled: wasCancelled)
        if let errorMessage, !wasCancelled {
            installError = errorMessage
        }
        installingToken = nil
        installStage = nil
        downloadFraction = nil
        installTask = nil
        activeInstallTaskID = nil
        startNextInstall()
        Task { await refreshCacheSize() }
    }

    private func startNextInstall() {
        guard installTask == nil, !installQueue.isEmpty else { return }
        let next = installQueue.removeFirst()
        if let index = tasks.firstIndex(where: { $0.token == next.token && $0.kind == .install && $0.status == .queued }) {
            tasks.remove(at: index)
        }
        startInstall(next)
    }

    func cancelInstall() {
        cancellation?.cancel()
        installTask?.cancel()
    }

    /// Splits a library progress message into a stage label for task
    /// cards: the raw download URL / ASCII bar is noise in the GUI.
    nonisolated static func taskStageText(from message: String) -> String {
        if message.hasPrefix("Downloading") { return "Downloading" }
        if message.contains("Checking signature") { return "Checking signature" }
        return message
    }

    func enqueueOrInstall(_ cask: Cask) {
        install(cask)
    }

    private func applySpinner(message: String, progressText: String?) {
        if message.hasPrefix("Downloading") {
            installStage = .downloading
            if let progressText, let percent = Self.percent(in: progressText) {
                downloadFraction = Double(percent) / 100
            }
        } else if message.contains("Checking signature") {
            installStage = .checking
            downloadFraction = 1
        } else if message.contains("Extracting") {
            installStage = .extracting
        } else if message.contains("Installing") {
            installStage = .installing
        }
    }

    static func percent(in progressText: String) -> Int? {
        guard let range = progressText.range(of: "%"),
              let start = progressText[..<range.lowerBound].lastIndex(where: { $0.isNumber })
        else { return nil }
        var value = ""
        var index = start
        while index >= progressText.startIndex, progressText[index].isNumber {
            value.insert(progressText[index], at: value.startIndex)
            index = progressText.index(before: index)
            if index < progressText.startIndex { break }
        }
        return Int(value)
    }

    func remove(token: String) async {
        guard removingToken == nil else { return }
        removingToken = token
        defer { removingToken = nil }
        let flag = CancellationFlag()
        cancellation = flag
        let reporter = GUIReporter()
        let taskID = UUID()
        activeRemoveTaskID = taskID
        let title = installedRecord(token)?.friendlyName ?? token
        tasks.append(ActivityTask(
            id: taskID, kind: .remove, token: token, friendlyName: title,
            stageText: "Removing", fraction: nil, cancellable: true, status: .running
        ))
        let box = WeakModelBox()
        box.model = self
        reporter.onUpdate = { message, _ in
            // GUIReporter delivers on the main queue and coalesces bursts;
            // hop formally to the main actor to touch the model.
            Task { @MainActor in
                box.model?.updateTask(id: taskID, AppModel.taskStageText(from: message), fraction: nil)
            }
        }
        let api = self.api
        let cache = self.cache
        var errorMessage: String?
        do {
            // removeDeclaredArtifacts blocks on subprocesses and file
            // deletions; keep it off the main actor (see startInstall).
            _ = try await Task.detached(priority: .utility) {
                try await runRemove(
                    name: token,
                    api: api,
                    cache: cache,
                    reporter: reporter,
                    cancellation: flag
                )
            }.value
            loadInstalled()
            await refreshCacheSize()
        } catch let error as SpigotError {
            errorMessage = flag.isCancelled ? nil : Self.message(for: error)
        } catch {
            errorMessage = flag.isCancelled ? nil : "\(error)"
        }
        completeTask(id: taskID, errorMessage: errorMessage, wasCancelled: flag.isCancelled)
        if let errorMessage, !flag.isCancelled {
            installError = errorMessage
        }
        activeRemoveTaskID = nil
    }

    private func updateTask(id: UUID, _ stageText: String, fraction: Double?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = stageText.trimmingCharacters(in: .whitespacesAndNewlines)
        tasks[index].stageText = trimmed.isEmpty ? tasks[index].stageText : trimmed
        tasks[index].fraction = fraction ?? tasks[index].fraction
    }

    private func completeTask(id: UUID, errorMessage: String?, wasCancelled: Bool) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        if wasCancelled {
            tasks[index].status = .cancelled
            tasks[index].stageText = "Cancelled"
            tasks[index].cancellable = false
        } else if let errorMessage {
            tasks[index].status = .failed(errorMessage)
            tasks[index].stageText = errorMessage
            tasks[index].cancellable = false
        } else {
            tasks[index].status = .finished
            tasks[index].stageText = "Finished"
            tasks[index].fraction = tasks[index].kind == .install ? 1 : tasks[index].fraction
            tasks[index].cancellable = false
        }
    }

    func finishTask(id: UUID) {
        // Retained for compatibility with older call sites; completion now
        // goes through completeTask so finished tasks stay visible.
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].status = .finished
        tasks[index].stageText = "Finished"
        tasks[index].cancellable = false
    }

    func dismissTask(_ task: ActivityTask) {
        tasks.removeAll { $0.id == task.id }
    }

    /// Removes every completed (terminal-state) task, leaving queued and
    /// running work untouched.
    func dismissCompletedTasks() {
        tasks = tasks.filter { task in
            task.status == .queued || task.status == .running
        }
    }

    func cancelTask(_ task: ActivityTask) {
        if task.status == .queued {
            installQueue.removeAll { $0.token == task.token }
            dismissTask(task)
            return
        }
        guard task.cancellable else { return }
        cancellation?.cancel()
        if task.kind == .install, task.id == activeInstallTaskID {
            installTask?.cancel()
        }
    }

    nonisolated static func message(for error: SpigotError) -> String {
        switch error {
        case .invalidCaskName(let name): "Invalid cask name: \(name)"
        case .caskNotFound(let name): "Cask '\(name)' not found."
        case .downloadFailed: "Download failed."
        case .noChecksum: "This cask doesn't publish a checksum, so spigot won't install it."
        case .checksumMismatch: "Checksum mismatch — the download doesn't match the published SHA-256."
        case .extractionFailed(let file): "Failed to extract \(file)."
        case .mountFailed(let file): "Failed to mount \(file)."
        case .unsupportedDownload(let file): "Sorry! I don't understand downloads named '\(file)'."
        case .cancelled: "Cancelled."
        case .failure(let message): message
        }
    }
}

@main
struct SpigotApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .frame(minWidth: 1180, minHeight: 720)
        }
        .defaultSize(width: 1180, height: 720)
        .windowResizability(.contentMinSize)
    }
}
