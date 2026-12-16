import Foundation

/// RealBank stores file references as classic Mac (HFS) paths: "Macintosh HD:Users:jyl:Documents:Compte B.rbk".
enum RBKPath {
    /// Name of the startup volume ("Macintosh HD" on most Macs).
    static var bootVolumeName: String {
        (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD"
    }

    static func hfs(from url: URL) -> String {
        let components = url.standardizedFileURL.pathComponents.dropFirst()   // drop "/"
        var parts = components.map { $0.replacingOccurrences(of: ":", with: "/") }
        if parts.first == "Volumes", parts.count > 1 {
            parts.removeFirst()                                                // "/Volumes/Disk/x" → "Disk:x"
        } else {
            parts.insert(bootVolumeName, at: 0)
        }
        return parts.joined(separator: ":")
    }

    static func url(fromHFS path: String) -> URL? {
        guard !path.isEmpty else { return nil }
        if path.hasPrefix("/") { return URL(fileURLWithPath: path) }           // already POSIX
        var parts = path.split(separator: ":", omittingEmptySubsequences: false).map {
            $0.replacingOccurrences(of: "/", with: ":")
        }
        guard parts.count > 1 else { return nil }
        let volume = parts.removeFirst()
        let rest = parts.joined(separator: "/")
        if volume == bootVolumeName { return URL(fileURLWithPath: "/" + rest) }
        let mounted = URL(fileURLWithPath: "/Volumes/\(volume)/\(rest)")
        if FileManager.default.fileExists(atPath: mounted.path) { return mounted }
        // Written on another Mac whose startup disk had another name: try it as the boot volume.
        return URL(fileURLWithPath: "/" + rest)
    }

    /// Finds a referenced file, also when the accounts were moved together to another folder or Mac
    /// (e.g. copied from the old Intel Mac): falls back to the same name next to `sibling`.
    static func resolve(_ path: String, near sibling: URL) -> URL? {
        if let u = url(fromHFS: path), FileManager.default.fileExists(atPath: u.path) { return u }
        let name = path.split(separator: path.hasPrefix("/") ? "/" : ":").last.map(String.init) ?? ""
        guard !name.isEmpty else { return nil }
        let local = sibling.deletingLastPathComponent().appendingPathComponent(name.replacingOccurrences(of: "/", with: ":"))
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }

    static func fileName(_ path: String) -> String {
        path.split(separator: path.hasPrefix("/") ? "/" : ":").last.map(String.init) ?? path
    }
}
