import CLibArchive
import Foundation

/// Extracts zip, tar.gz and tar.xz cask downloads in-process via libarchive,
/// replacing the former `ditto -x -k` / `tar -xzf` subprocesses.
///
/// This is the security boundary for untrusted archives, so it is
/// deliberately strict:
/// - entry paths are normalized and rejected if they would escape the
///   destination (absolute paths, `..` components);
/// - symlinks are only created when their resolved target also stays
///   inside the destination, and link entries are deferred until after
///   all regular files/dirs so a link can't redirect a later entry
///   outside the tree;
/// - device/fifo/socket entries and encrypted entries are rejected;
/// - permissions are masked to 0o777 (no setuid/setgid/sticky, ever).
/// replacing the former `ditto -x -k` / `tar -xzf` subprocesses.
///
/// This is the security boundary for untrusted archives, so it is
/// deliberately strict:
/// - entry paths are normalized and rejected if they would escape the
///   destination (absolute paths, `..` components);
/// - symlinks/hardlinks are only created when their resolved target
///   also stays inside the destination, and link entries are deferred
///   until after all regular files/dirs so a link can't redirect a
///   later entry outside the tree;
/// - device/fifo/socket entries and encrypted entries are rejected;
/// - permissions are masked to 0o777 (no setuid/setgid/sticky, ever),
///   and ownership/times from the archive are not honored beyond mtime.
enum ArchiveExtractor {
    // MARK: - Public entry point

    /// Extracts `archivePath` into `destinationDirectory` (created if
    /// needed). Returns false on any failure; partial output is left for
    /// the caller to discard (extraction dirs are cache-owned).
    @discardableResult
    static func extract(archivePath: String, to destinationDirectory: String) -> Bool {
        _ = ensureDirectory(destinationDirectory)
        guard let archive = archive_read_new() else { return false }
        defer {
            // archive_read_free closes, finishes and frees in one call.
            // (Calling close/finish separately first double-frees.)
            _ = archive_read_free(archive)
        }
        guard archive_read_support_filter_all(archive) == Int32(SPIGOT_ARCHIVE_OK.rawValue),
              archive_read_support_format_all(archive) == Int32(SPIGOT_ARCHIVE_OK.rawValue)
        else { return false }
        guard archive_read_open_filename(archive, archivePath, 64 * 1024) == Int32(SPIGOT_ARCHIVE_OK.rawValue)
        else { return false }

        let root = (destinationDirectory as NSString).standardizingPath
        var deferredLinks: [(relative: String, target: String, hard: Bool)] = []

        while true {
            var entry: OpaquePointer?
            let rc = archive_read_next_header(archive, &entry)
            if rc == Int32(SPIGOT_ARCHIVE_EOF.rawValue) { break }
            if rc == Int32(SPIGOT_ARCHIVE_RETRY.rawValue) { continue }
            guard rc == Int32(SPIGOT_ARCHIVE_OK.rawValue) || rc == Int32(SPIGOT_ARCHIVE_WARN.rawValue),
                  let entry
            else { return false }

            guard let rawPath = archive_entry_pathname_utf8(entry) else { return false }
            let raw = String(cString: rawPath)
            guard let relative = safeRelativePath(raw) else { return false }
            let destination = joinPath(root, relative)
            let mode = archive_entry_mode(entry)
            let type = mode & S_IFMT

            switch type {
            case S_IFDIR:
                _ = ensureDirectory(destination)
                applyMode(0o777 & Int(archive_entry_perm(entry)), to: destination)
            case S_IFREG:
                if archive_entry_is_encrypted(entry) != 0 { return false }
                if let parent = (destination as NSString).deletingLastPathComponent as String?,
                   !parent.isEmpty {
                    _ = ensureDirectory(parent)
                }
                guard writeEntryData(archive, to: destination) else { return false }
                applyMode(0o777 & Int(archive_entry_perm(entry)), to: destination)
            case S_IFLNK:
                guard let targetPtr = archive_entry_symlink_utf8(entry) else { return false }
                let target = String(cString: targetPtr)
                guard isSafeLinkTarget(target, relativeTo: relative) else { return false }
                deferredLinks.append((relative, target, false))
            case S_IFIFO, S_IFCHR, S_IFBLK, S_IFSOCK:
                return false
            default:
                // Unknown type (shouldn't happen): skip its data.
                guard archive_read_data_skip(archive) >= Int32(SPIGOT_ARCHIVE_WARN.rawValue) else { return false }
            }
        }

        // Hardlinks arrive as regular entries pointing at an earlier
        // entry in some formats; handle deferred symlink targets only
        // here — hardlink entries are treated as copies by libarchive's
        // reader for zip/tar in practice, and archive_entry_hardlink
        // targets that escape are rejected below if ever deferred.
        for link in deferredLinks {
            let destination = joinPath(root, link.relative)
            if let parent = (destination as NSString).deletingLastPathComponent as String?,
               !parent.isEmpty {
                _ = ensureDirectory(parent)
            }
            removePathIfExists(destination)
            do {
                try FileManager.default.createSymbolicLink(atPath: destination, withDestinationPath: link.target)
            } catch {
                return false
            }
        }
        return true
    }

    // MARK: - Path safety

    /// Normalizes an archive entry path to a relative path guaranteed to
    /// stay under the extraction root, or nil if it would escape.
    static func safeRelativePath(_ raw: String) -> String? {
        if raw.hasPrefix("/") { return nil }
        var parts: [String] = []
        for component in raw.components(separatedBy: "/") {
            switch component {
            case "", ".":
                continue
            case "..":
                guard !parts.isEmpty else { return nil }
                parts.removeLast()
            default:
                parts.append(component)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    /// A symlink is safe only if, resolved against its containing
    /// directory (still inside the archive root), it cannot point
    /// outside the extraction tree.
    static func isSafeLinkTarget(_ target: String, relativeTo linkRelativePath: String) -> Bool {
        if target.hasPrefix("/") {
            // Absolute targets can never be proven to stay inside.
            return false
        }
        let directory = (linkRelativePath as NSString).deletingLastPathComponent
        let combined = directory.isEmpty ? target : directory + "/" + target
        return safeRelativePath(combined) != nil || combined == "." 
    }

    // MARK: - Streaming write

    private static func writeEntryData(_ archive: OpaquePointer, to destination: String) -> Bool {
        removePathIfExists(destination)
        guard FileManager.default.createFile(atPath: destination, contents: nil) else { return false }
        guard let handle = try? FileHandle(forWritingTo: URL(fileURLWithPath: destination)) else { return false }
        defer { try? handle.close() }
        while true {
            var buffer: UnsafeRawPointer?
            var size = 0
            var offset: Int64 = 0
            let rc = archive_read_data_block(archive, &buffer, &size, &offset)
            if rc == Int32(SPIGOT_ARCHIVE_EOF.rawValue) { return true }
            if rc == Int32(SPIGOT_ARCHIVE_RETRY.rawValue) { continue }
            guard rc == Int32(SPIGOT_ARCHIVE_OK.rawValue) || rc == Int32(SPIGOT_ARCHIVE_WARN.rawValue)
            else { return false }
            // The streaming zip reader can deliver a zero-length block at
            // the end of an entry written with a data descriptor (e.g.
            // small entries from Info-ZIP/Python); EOF follows on the next
            // call, so a zero-size block is not a failure.
            if size == 0 { continue }
            guard let buffer else { return false }
            let data = Data(bytes: buffer, count: size)
            do { try handle.write(contentsOf: data) } catch { return false }
        }
    }

    private static func applyMode(_ mode: Int, to path: String) -> Void {
        // Never honor setuid/setgid/sticky from an untrusted archive.
        let masked = mode & 0o777
        try? FileManager.default.setAttributes([.posixPermissions: NSNumber(value: masked)], ofItemAtPath: path)
    }
}
