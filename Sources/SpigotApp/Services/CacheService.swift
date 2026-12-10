import Foundation
import SpigotKit

/// Cache footprint and cleaning.
enum CacheService {
    static func directorySize(atPath path: String) -> Int64 {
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

    static func size(of cache: CachePaths) async -> Int64 {
        let path = cache.cacheDirectory
        return await Task.detached(priority: .utility) {
            directorySize(atPath: path)
        }.value
    }

    /// Deletes the cache (`runClean`'s result: whether the directory is
    /// gone afterwards), so callers can surface a failure.
    static func clean(_ cache: CachePaths, reporter: (any SpigotKit.ProgressReporting)? = nil) async -> Bool {
        await Task.detached(priority: .utility) { runClean(cache: cache, reporter: reporter) }.value
    }
}
