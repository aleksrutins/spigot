import Foundation

/// Recursive copy built on the public `copyfile` API (the same engine
/// `ditto` uses), preserving ACLs, extended attributes, resource forks,
/// modes and symlink structure. Tries an APFS clone first and falls back
/// to a full metadata-preserving copy when cloning isn't possible
/// (cross-volume, unsupported filesystem, ...).
@discardableResult
func copyPathRecursively(from source: String, to destination: String) -> Bool {
    func attempt(flags: copyfile_flags_t) -> Bool {
        guard let state = copyfile_state_alloc() else { return false }
        defer { copyfile_state_free(state) }
        return copyfile(source, destination, state, flags) == 0
    }

    let metadataAndData: copyfile_flags_t = UInt32(COPYFILE_ALL) | UInt32(COPYFILE_RECURSIVE) | UInt32(COPYFILE_CLONE)
    if attempt(flags: metadataAndData) {
        return true
    }
    removePathIfExists(destination)
    let plain: copyfile_flags_t = UInt32(COPYFILE_ALL) | UInt32(COPYFILE_RECURSIVE)
    return attempt(flags: plain)
}
