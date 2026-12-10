import Foundation
import SpigotKit
import SwiftUI

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query = ""
    @Published var results: [CaskSearchEntry] = []
    @Published var isLoadingEntries = false
    @Published var searchError: String?

    @Published var selectedToken: String?
    @Published var detail: Cask?
    @Published var detailLoading = false
    @Published var detailError: String?

    private let service: CaskService
    private var allEntries: [CaskSearchEntry]?

    init(service: CaskService = CaskService()) {
        self.service = service
    }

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
                allEntries = try await service.searchEntries()
            } catch let error as SpigotError {
                searchError = ErrorFormatting.message(for: error)
                return
            } catch {
                searchError = "\(error)"
                return
            }
        }
        guard let allEntries else { return }
        do {
            results = try service.filter(entries: allEntries, query: trimmed)
            searchError = nil
            // Defer selection fix-ups: performSearch can be triggered from
            // .task(id:) during a view update, and publishing selection
            // changes synchronously there triggers SwiftUI's
            // "publishing changes from within view updates" warning.
            let currentSelection = selectedToken
            let available = results
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let currentSelection, !available.contains(where: { $0.token == currentSelection }) {
                    selectedToken = nil
                }
                if selectedToken == nil {
                    selectedToken = available.first?.token
                }
            }
        } catch let error as SpigotError {
            searchError = ErrorFormatting.message(for: error)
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
            detail = try await service.cask(token: token)
        } catch let error as SpigotError {
            detail = nil
            detailError = ErrorFormatting.message(for: error)
        } catch {
            detail = nil
            detailError = "\(error)"
        }
    }
}
