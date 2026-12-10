import Foundation
import SpigotKit
import SwiftUI

@MainActor
final class InstallViewModel: ObservableObject {
    @Published var installingToken: String?
    @Published var installStage: InstallStage?
    @Published var downloadFraction: Double?
    @Published var installError: String?
    @Published var removingToken: String?
    @Published var isCleaningCache = false
    @Published var installQueue: [Cask] = []

    var service = CaskService()
    var cache = CachePaths.fromEnvironment()
    var installedTitleProvider: (String) -> String = { $0 }
    var onInstalledChanged: (() -> Void)?
    var onCacheRefresh: (() async -> Void)?

    private var cancellation: CancellationFlag?
    private var installTask: Task<Void, Never>?
    private var activeInstallTaskID: UUID?
    private var activeRemoveTaskID: UUID?

    var isInstalling: Bool { installTask != nil }

    func isActiveTask(_ token: String) -> Bool {
        installingToken == token || removingToken == token || installQueue.contains { $0.token == token }
    }

    func isRemoving(_ token: String) -> Bool { removingToken == token }

    func install(_ cask: Cask, tasks: TasksViewModel, isInstalled: Bool) {
        guard !isInstalled,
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
        startInstall(cask, tasks: tasks)
    }

    private func startInstall(_ cask: Cask, tasks: TasksViewModel) {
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
        let box = WeakInstallBox()
        box.model = self
        reporter.onUpdate = { message, progressText in
            Task { @MainActor in
                box.model?.applySpinner(message: message, progressText: progressText)
                box.model?.updateCard(tasks: tasks, id: taskID, ErrorFormatting.taskStageText(from: message), fraction: box.model?.downloadFraction)
            }
        }

        let api = service.api
        let cache = self.cache
        installTask = Task.detached(priority: .utility) {
            var errorMessage: String?
            do {
                _ = try await InstallService.install(
                    token: cask.token, api: api, cache: cache,
                    reporter: reporter, cancellation: flag
                )
            } catch let error as SpigotError {
                errorMessage = flag.isCancelled ? nil : ErrorFormatting.message(for: error)
            } catch {
                errorMessage = flag.isCancelled ? nil : "\(error)"
            }
            let cancelled = flag.isCancelled
            await MainActor.run {
                box.model?.installDidFinish(
                    id: taskID, tasks: tasks,
                    errorMessage: errorMessage, wasCancelled: cancelled
                )
            }
        }
    }

    private func installDidFinish(id: UUID, tasks: TasksViewModel, errorMessage: String?, wasCancelled: Bool) {
        onInstalledChanged?()
        tasks.complete(id: id, errorMessage: errorMessage, wasCancelled: wasCancelled)
        if let errorMessage, !wasCancelled {
            installError = errorMessage
        }
        installingToken = nil
        installStage = nil
        downloadFraction = nil
        installTask = nil
        activeInstallTaskID = nil
        startNextInstall(tasks: tasks)
        Task { await onCacheRefresh?() }
    }

    private func startNextInstall(tasks: TasksViewModel) {
        guard installTask == nil, !installQueue.isEmpty else { return }
        let next = installQueue.removeFirst()
        tasks.removeQueuedInstall(token: next.token)
        startInstall(next, tasks: tasks)
    }

    func cancelInstall() {
        cancellation?.cancel()
        installTask?.cancel()
    }

    func cancelTask(_ task: ActivityTask, tasks: TasksViewModel) {
        if task.status == .queued {
            installQueue.removeAll { $0.token == task.token }
            tasks.dismiss(task)
            return
        }
        guard task.cancellable else { return }
        cancellation?.cancel()
        if task.kind == .install, task.id == activeInstallTaskID {
            installTask?.cancel()
        }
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

    private func updateCard(tasks: TasksViewModel, id: UUID, _ stageText: String, fraction: Double?) {
        tasks.update(id: id, stageText, fraction: fraction)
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

    func remove(token: String, tasks: TasksViewModel) async {
        guard removingToken == nil else { return }
        removingToken = token
        defer { removingToken = nil }
        let flag = CancellationFlag()
        cancellation = flag
        let reporter = GUIReporter()
        let taskID = UUID()
        activeRemoveTaskID = taskID
        let title = installedTitleProvider(token)
        tasks.append(ActivityTask(
            id: taskID, kind: .remove, token: token, friendlyName: title,
            stageText: "Removing", fraction: nil, cancellable: true, status: .running
        ))
        let box = WeakInstallBox()
        box.model = self
        reporter.onUpdate = { message, _ in
            Task { @MainActor in
                box.model?.updateCard(tasks: tasks, id: taskID, ErrorFormatting.taskStageText(from: message), fraction: nil)
            }
        }
        var errorMessage: String?
        do {
            _ = try await InstallService.remove(
                token: token, api: service.api, cache: cache,
                reporter: reporter, cancellation: flag
            )
            onInstalledChanged?()
            await onCacheRefresh?()
        } catch let error as SpigotError {
            errorMessage = flag.isCancelled ? nil : ErrorFormatting.message(for: error)
        } catch {
            errorMessage = flag.isCancelled ? nil : "\(error)"
        }
        tasks.complete(id: taskID, errorMessage: errorMessage, wasCancelled: flag.isCancelled)
        if let errorMessage, !flag.isCancelled {
            installError = errorMessage
        }
        activeRemoveTaskID = nil
    }

    /// Clears the download cache as a task, mirroring `remove`: a card in
    /// the Tasks popover for the duration, then finished/failed like any
    /// other task. Deleting the cache directory is a single
    /// uninterruptible step, so the task is not cancellable.
    func cleanCache(tasks: TasksViewModel) async {
        guard !isCleaningCache else { return }
        isCleaningCache = true
        defer { isCleaningCache = false }

        let taskID = UUID()
        tasks.append(ActivityTask(
            id: taskID, kind: .cleanCache, token: "cache", friendlyName: "Cache",
            stageText: "Deleting cache", fraction: nil, cancellable: false, status: .running
        ))
        let reporter = GUIReporter()
        let box = WeakInstallBox()
        box.model = self
        reporter.onUpdate = { message, _ in
            Task { @MainActor in
                box.model?.updateCard(tasks: tasks, id: taskID, ErrorFormatting.taskStageText(from: message), fraction: nil)
            }
        }
        let cleaned = await CacheService.clean(cache, reporter: reporter)
        await onCacheRefresh?()
        let errorMessage = cleaned ? nil : "Failed to delete the cache at \(cache.cacheDirectory)."
        tasks.complete(id: taskID, errorMessage: errorMessage, wasCancelled: false)
        if let errorMessage {
            installError = errorMessage
        }
    }
}

/// Weak, nonisolated box for the (MainActor-isolated) install view model,
/// so the reporter's @Sendable closure can capture it safely.
final class WeakInstallBox: @unchecked Sendable {
    weak var model: InstallViewModel?
}
