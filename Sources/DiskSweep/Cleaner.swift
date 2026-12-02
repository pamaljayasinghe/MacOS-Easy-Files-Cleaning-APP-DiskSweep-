import Foundation

/// Removes files safely: Move to Trash by default, permanent delete only when asked.
enum Cleaner {
    struct Outcome: Sendable {
        var removed: Set<String> = []
        var updatedSizes: [String: Int64] = [:]
        var removedBytes: Int64 = 0
        var failures: [String] = []

        func summary(permanently: Bool) -> String {
            var text: String
            if removed.isEmpty && removedBytes == 0 {
                text = "Nothing was removed."
            } else if permanently {
                text = "Deleted \(removed.count) item(s) and freed \(removedBytes.bytes)."
            } else {
                text = "Moved \(removed.count) item(s) (\(removedBytes.bytes)) to the Trash.\nEmpty the Trash (Caches & Junk › Trash) to actually free the space. Until then you can restore anything from the Trash."
            }
            if !failures.isEmpty {
                text += "\n\nSkipped \(failures.count):\n" + failures.prefix(6).joined(separator: "\n")
                if failures.count > 6 { text += "\n…and \(failures.count - 6) more" }
            }
            return text
        }
    }

    private static let fm = FileManager.default

    /// Never allow removing these folders themselves or anything in system locations.
    static func isProtected(_ url: URL) -> Bool {
        let p = url.standardizedFileURL.resolvingSymlinksInPath().path
        let home = Scanner.home.path
        let exact: Set<String> = [
            "/", "/Users", "/Applications", "/Volumes", home,
            home + "/Library", home + "/Library/Caches", home + "/Library/Application Support",
            home + "/Desktop", home + "/Documents", home + "/Downloads", home + "/Pictures",
            home + "/Movies", home + "/Music", home + "/Applications", home + "/.Trash",
        ]
        if exact.contains(p) { return true }
        let systemPrefixes = ["/System", "/bin", "/sbin", "/usr", "/private", "/Library", "/etc", "/var", "/dev", "/cores"]
        return systemPrefixes.contains { p == $0 || p.hasPrefix($0 + "/") }
    }

    private static func remove(_ url: URL, permanently: Bool) throws {
        if permanently {
            try fm.removeItem(at: url)
        } else {
            try fm.trashItem(at: url, resultingItemURL: nil)
        }
    }

    static func clean(_ items: [FileItem], permanently: Bool) -> Outcome {
        var outcome = Outcome()
        for item in items {
            let permanent = permanently || item.permanentOnly
            if item.contentsOnly && item.isDirectory {
                // Empty the folder but keep it (cache folders, Logs, Trash…).
                guard let children = try? fm.contentsOfDirectory(at: item.url, includingPropertiesForKeys: nil, options: []) else {
                    outcome.failures.append("\(item.title): no permission to read it")
                    continue
                }
                var failed = 0
                for child in children where !isProtected(child) {
                    do { try remove(child, permanently: permanent) } catch { failed += 1 }
                }
                let remaining = Scanner.directorySize(item.url)
                outcome.removedBytes += max(0, item.size - remaining)
                if remaining < 256 * .kb {
                    outcome.removed.insert(item.id)
                } else {
                    outcome.updatedSizes[item.id] = remaining
                    if failed > 0 { outcome.failures.append("\(item.title): \(failed) item(s) in use or protected") }
                }
            } else {
                if isProtected(item.url) {
                    outcome.failures.append("\(item.title): protected location")
                    continue
                }
                do {
                    try remove(item.url, permanently: permanent)
                    outcome.removed.insert(item.id)
                    outcome.removedBytes += item.size
                } catch {
                    outcome.failures.append("\(item.title): \(error.localizedDescription)")
                }
            }
        }
        return outcome
    }
}
