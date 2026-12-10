import Foundation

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
