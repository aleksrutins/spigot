import Combine
import Foundation
import SpigotKit
import SwiftUI

/// Root coordinator: owns the services and the per-feature view models,
/// and forwards the surface the views bind to. Feature logic lives in
/// the child view models; kit/network/file work lives in the services.
@MainActor
final class AppModel: ObservableObject {
    let caskService = CaskService()
    let registryService: RegistryService
    let cache: CachePaths

    let searchModel = SearchViewModel()
    let installedModel = InstalledViewModel()
    let tasksModel = TasksViewModel()
    let installModel = InstallViewModel()

    @Published var section: SidebarSection = .search

    private var cancellables: Set<AnyCancellable> = []

    init(cache: CachePaths = CachePaths.fromEnvironment()) {
        self.cache = cache
        self.registryService = RegistryService(cache: cache)
        installedModel.setup(registry: registryService)
        installModel.service = caskService
        installModel.cache = cache
        installModel.installedTitleProvider = { [weak self] token in
            self?.installedModel.record(token)?.friendlyName ?? token
        }
        installModel.onInstalledChanged = { [weak self] in
            self?.installedModel.loadInstalled()
        }
        installModel.onCacheRefresh = { [weak self] in
            await self?.refreshCacheSize()
        }
        // Forward child view-model changes: ContentView observes AppModel,
        // but selection/detail/tasks state lives in the child models.
        // Without this, their @Published updates never reach the root
        // view and the detail pane stays stale when a row is selected.
        searchModel.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        installedModel.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        tasksModel.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        installModel.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        installedModel.loadInstalled()
        Task { await refreshCacheSize() }
    }

    var isInstalling: Bool { installModel.isInstalling }

    func isInstalled(_ token: String) -> Bool {
        installedModel.isInstalled(token)
    }

    func installedRecord(_ token: String) -> InstalledCaskRecord? {
        installedModel.record(token)
    }

    func isActiveTask(_ token: String) -> Bool {
        installModel.isActiveTask(token)
    }

    func isRemoving(_ token: String) -> Bool {
        installModel.isRemoving(token)
    }

    func isCleaningCache() -> Bool {
        installModel.isCleaningCache
    }

    func loadInstalled() {
        installedModel.loadInstalled()
    }

    func refreshCacheSize() async {
        installedModel.cacheBytes = await CacheService.size(of: cache)
    }

    func cleanCache() async {
        await installModel.cleanCache(tasks: tasksModel)
    }

    func install(_ cask: Cask) {
        installModel.install(cask, tasks: tasksModel, isInstalled: isInstalled(cask.token))
    }

    func cancelInstall() {
        installModel.cancelInstall()
    }

    func remove(token: String) async {
        await installModel.remove(token: token, tasks: tasksModel)
        installedModel.loadInstalled()
    }
}
