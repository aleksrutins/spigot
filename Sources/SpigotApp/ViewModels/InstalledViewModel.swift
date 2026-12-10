import Foundation
import SpigotKit
import SwiftUI

@MainActor
final class InstalledViewModel: ObservableObject {
    @Published var installed: [InstalledCaskRecord] = []
    @Published var selectedInstalledToken: String?
    @Published var installedDetail: Cask?
    @Published var cacheBytes: Int64 = 0

    private var registry: RegistryService?

    func setup(registry: RegistryService) {
        self.registry = registry
    }

    func loadInstalled() {
        guard let registry else { return }
        installed = registry.load()
        // Defer selection fix-ups (see SearchViewModel.performSearch):
        // loadInstalled runs from install/remove completion and init,
        // and publishing selection there can land inside a view update.
        let currentSelection = selectedInstalledToken
        let available = installed
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let currentSelection, !available.contains(where: { $0.token == currentSelection }) {
                selectedInstalledToken = available.first?.token
            } else if selectedInstalledToken == nil {
                selectedInstalledToken = available.first?.token
            }
        }
    }

    func isInstalled(_ token: String) -> Bool {
        installed.contains { $0.token == token }
    }

    func record(_ token: String) -> InstalledCaskRecord? {
        installed.first { $0.token == token }
    }

    func loadInstalledDetail(token: String, service: CaskService) async {
        // Best effort: the registry record alone is enough to render the
        // basics; a fresh fetch adds homepage/artifacts when online.
        installedDetail = try? await service.cask(token: token)
    }
}
