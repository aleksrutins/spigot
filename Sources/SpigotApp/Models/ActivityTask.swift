import Foundation

enum TaskKind: String {
    case install
    case remove
    case cleanCache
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
