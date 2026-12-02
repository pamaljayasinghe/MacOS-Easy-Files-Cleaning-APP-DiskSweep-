import Foundation
import AppKit
import CryptoKit

enum ScanError: LocalizedError {
    case noAccess(String)
    var errorDescription: String? {
        switch self {
        case .noAccess(let path):
            return "DiskSweep can't read \(path). Allow access in System Settings › Privacy & Security › Files and Folders (or Full Disk Access)."
        }
    }
}

/// All file-system scanning. Everything here is synchronous and meant to run on a background task.
enum Scanner {
    typealias Progress = @Sendable (String) -> Void

    static let fm = FileManager.default
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let downloads = home.appendingPathComponent("Downloads")

    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isPackageKey, .isSymbolicLinkKey,
        .fileSizeKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey,
        .contentModificationDateKey, .addedToDirectoryDateKey,
    ]

    /// Folders never worth walking when scanning from "/".
    private static let skippedSystemPaths: Set<String> = [
        "/System", "/Volumes", "/dev", "/private", "/Library", "/usr", "/bin", "/sbin", "/cores", "/opt/homebrew/Cellar",
    ]

    /// App "library" bundles that must be managed from their own app.
    private static let libraryPackageExts: Set<String> = [
        "photoslibrary", "photolibrary", "musiclibrary", "tvlibrary", "aplibrary", "fcpbundle", "imovielibrary", "migratedphotolibrary",
    ]

    // MARK: Sizes

    static func allocatedSize(_ v: URLResourceValues?) -> Int64 {
        guard let v else { return 0 }
        return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? v.fileSize ?? 0)
    }

    /// Recursive on-disk size of a folder (or a single file).
    static func directorySize(_ url: URL) -> Int64 {
        let sizeKeys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        if let v = try? url.resourceValues(forKeys: [.isDirectoryKey]), v.isDirectory != true {
            return allocatedSize(try? url.resourceValues(forKeys: sizeKeys))
        }
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: Array(sizeKeys), options: [],
                                    errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in e {
            if Task.isCancelled { break }
            autoreleasepool {
                if let v = try? child.resourceValues(forKeys: sizeKeys), v.isRegularFile == true {
                    total += allocatedSize(v)
                }
            }
        }
        return total
    }

    static func makeItem(_ url: URL, _ v: URLResourceValues, size: Int64? = nil, useAddedDate: Bool = false) -> FileItem {
        let isDir = v.isDirectory ?? false
        let isPkg = v.isPackage ?? false
        let s = size ?? (isDir ? directorySize(url) : allocatedSize(v))
        let date = useAddedDate ? (v.addedToDirectoryDate ?? v.contentModificationDate) : v.contentModificationDate
        var item = FileItem(url: url, size: s, category: FileCategory.classify(url, isDirectory: isDir, isPackage: isPkg),
                            date: date, isDirectory: isDir)
        if libraryPackageExts.contains(url.pathExtension.lowercased()) {
            item.risky = true
            item.note = "App library — clean it up from inside its app instead"
        } else if let folder = url.pathComponents.first(where: { projectInternalFolders.contains($0) }) {
            item.risky = true
            item.note = "Inside a project's \(folder) folder — deleting it can break the project"
        } else if url.path.hasPrefix(home.path + "/Library/") {
            item.risky = true
            item.note = "Inside ~/Library — may be app data"
        }
        return item
    }

    // MARK: Walking

    /// Walks a folder tree, skipping the Trash, system folders and (optionally) ~/Library.
    /// Packages (.app, .photoslibrary …) are reported once and not descended into.
    /// Project internals: deleting single files inside these breaks the project (e.g. git pack files).
    static let projectInternalFolders: Set<String> = [".git", "node_modules", ".venv", "venv", "Pods", "__pycache__", ".svn", ".hg"]

    static func walk(root: URL, includeLibrary: Bool, skipProjectInternals: Bool = false,
                     progress: Progress, visit: (URL, URLResourceValues) -> Void) {
        let libraryPath = home.appendingPathComponent("Library").path
        let trashPath = home.appendingPathComponent(".Trash").path
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsPackageDescendants],
                                    errorHandler: { _, _ in true }) else { return }
        var count = 0
        for case let url as URL in e {
            if Task.isCancelled { return }
            autoreleasepool {
                count += 1
                if count % 500 == 0 {
                    progress("Scanned \(count.formatted()) items — \(url.deletingLastPathComponent().abbreviatedPath)")
                }
                guard let v = try? url.resourceValues(forKeys: keys), v.isSymbolicLink != true else { return }
                if v.isDirectory == true && v.isPackage != true {
                    let p = url.path
                    if p == trashPath || (!includeLibrary && p == libraryPath) || skippedSystemPaths.contains(p)
                        || (skipProjectInternals && projectInternalFolders.contains(url.lastPathComponent)) {
                        e.skipDescendants()
                    }
                    return
                }
                visit(url, v)
            }
        }
    }

    // MARK: Large files

    static func scanLargeFiles(root: URL, minSize: Int64, includeLibrary: Bool, progress: Progress) -> [FileItem] {
        var results: [FileItem] = []
        walk(root: root, includeLibrary: includeLibrary, progress: progress) { url, v in
            if v.isPackage == true {
                let size = directorySize(url)
                if size >= minSize { results.append(makeItem(url, v, size: size)) }
            } else if v.isRegularFile == true {
                let size = allocatedSize(v)
                if size >= minSize { results.append(makeItem(url, v, size: size)) }
            }
        }
        return results.sorted { $0.size > $1.size }
    }

    // MARK: Downloads (top-level items, folders measured as a whole)

    static func scanTopLevel(_ dir: URL, progress: Progress) throws -> [FileItem] {
        let children: [URL]
        do {
            children = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        } catch {
            throw ScanError.noAccess(dir.abbreviatedPath)
        }
        var results: [FileItem] = []
        for (i, url) in children.enumerated() {
            if Task.isCancelled { break }
            progress("Measuring \(i + 1) of \(children.count): \(url.lastPathComponent)")
            guard let v = try? url.resourceValues(forKeys: keys), v.isSymbolicLink != true else { continue }
            results.append(makeItem(url, v, useAddedDate: true))
        }
        return results.sorted { $0.size > $1.size }
    }

    // MARK: Caches & junk

    private struct JunkSpec {
        let title: String
        let path: String
        let note: String
        var risky = false
        var permanentOnly = false
    }

    private static let junkSpecs: [JunkSpec] = [
        JunkSpec(title: "Trash", path: ".Trash", note: "Files already in the Trash. Removing them empties the Trash permanently.", permanentOnly: true),
        JunkSpec(title: "User Logs", path: "Library/Logs", note: "Diagnostic and crash logs. Safe to delete."),
        JunkSpec(title: "Xcode DerivedData", path: "Library/Developer/Xcode/DerivedData", note: "Build intermediates. Xcode rebuilds them."),
        JunkSpec(title: "Xcode iOS DeviceSupport", path: "Library/Developer/Xcode/iOS DeviceSupport", note: "Device debug symbols. Re-downloaded when you plug in a device."),
        JunkSpec(title: "Xcode watchOS DeviceSupport", path: "Library/Developer/Xcode/watchOS DeviceSupport", note: "Device debug symbols. Re-downloaded when needed."),
        JunkSpec(title: "Xcode Archives", path: "Library/Developer/Xcode/Archives", note: "Old app archives. Keep them if you need to read crash reports for shipped builds.", risky: true),
        JunkSpec(title: "Simulator Caches", path: "Library/Developer/CoreSimulator/Caches", note: "iOS Simulator caches. Rebuilt automatically."),
        JunkSpec(title: "npm cache", path: ".npm/_cacache", note: "Downloaded npm packages. Re-downloaded when needed."),
        JunkSpec(title: "Yarn cache", path: "Library/Caches/Yarn", note: "Downloaded Yarn packages."),
        JunkSpec(title: "Gradle caches", path: ".gradle/caches", note: "Gradle build/dependency cache."),
        JunkSpec(title: "CocoaPods cache", path: "Library/Caches/CocoaPods", note: "Downloaded pods."),
        JunkSpec(title: "~/.cache", path: ".cache", note: "Generic tool caches (pip, huggingface, etc.)."),
        JunkSpec(title: "VS Code cache", path: "Library/Application Support/Code/Cache", note: "Editor cache. Rebuilt automatically."),
        JunkSpec(title: "VS Code cached data", path: "Library/Application Support/Code/CachedData", note: "Editor cached data. Rebuilt automatically."),
        JunkSpec(title: "Unity cache", path: "Library/Unity/cache", note: "Unity package cache. Re-downloaded when needed."),
        JunkSpec(title: "Mail downloads", path: "Library/Containers/com.apple.mail/Data/Library/Mail Downloads", note: "Attachments you opened from Mail."),
        JunkSpec(title: "iPhone / iPad backups", path: "Library/Application Support/MobileSync/Backup", note: "Local device backups. Only delete if you back up to iCloud or elsewhere.", risky: true),
    ]

    /// Paths covered by a dedicated spec, so they are not listed twice under ~/Library/Caches.
    private static var specPaths: Set<String> { Set(junkSpecs.map { home.appendingPathComponent($0.path).path }) }

    static func scanJunk(progress: Progress) -> [FileItem] {
        var results: [FileItem] = []
        for spec in junkSpecs {
            if Task.isCancelled { break }
            let url = home.appendingPathComponent(spec.path)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            progress("Checking \(spec.title)…")
            let size = directorySize(url)
            guard size > 0 else { continue }
            let v = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            var item = FileItem(url: url, size: size, category: .caches, date: v?.contentModificationDate, isDirectory: true, title: spec.title)
            item.note = spec.note
            item.contentsOnly = true
            item.risky = spec.risky
            item.permanentOnly = spec.permanentOnly
            results.append(item)
        }

        let caches = home.appendingPathComponent("Library/Caches")
        let skip = specPaths
        let children = (try? fm.contentsOfDirectory(at: caches, includingPropertiesForKeys: Array(keys), options: [])) ?? []
        for url in children where !skip.contains(url.path) {
            if Task.isCancelled { break }
            progress("Measuring cache: \(url.lastPathComponent)")
            let v = try? url.resourceValues(forKeys: keys)
            let isDir = v?.isDirectory ?? false
            let size = isDir ? directorySize(url) : allocatedSize(v)
            guard size >= 512 * .kb else { continue }
            var item = FileItem(url: url, size: size, category: .caches, date: v?.contentModificationDate,
                                isDirectory: isDir, title: "\(friendlyName(url.lastPathComponent)) cache")
            item.note = "App cache — recreated automatically when needed"
            item.contentsOnly = isDir
            results.append(item)
        }
        return results.sorted { $0.size > $1.size }
    }

    /// Turns "com.google.Chrome" into "Google Chrome" when the app is installed.
    static func friendlyName(_ id: String) -> String {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return app.deletingPathExtension().lastPathComponent
        }
        return id
    }

    // MARK: Duplicates

    static func scanDuplicates(root: URL, minSize: Int64, includeLibrary: Bool, progress: Progress) -> [FileItem] {
        var bySize: [Int64: [(URL, URLResourceValues)]] = [:]
        walk(root: root, includeLibrary: includeLibrary, skipProjectInternals: true, progress: progress) { url, v in
            guard v.isRegularFile == true, let s = v.fileSize, Int64(s) >= minSize else { return }
            bySize[Int64(s), default: []].append((url, v))
        }

        let candidates = bySize.filter { $0.value.count > 1 }.sorted { $0.key > $1.key }
        var results: [FileItem] = []
        var groupID = 0
        let partialLimit = 64 * 1024

        for (index, entry) in candidates.enumerated() {
            if Task.isCancelled { break }
            progress("Comparing contents: \(index + 1) of \(candidates.count) size groups")
            let (fileSize, files) = entry

            var byPartial: [String: [(URL, URLResourceValues)]] = [:]
            for f in files {
                if let h = hash(f.0, limit: partialLimit) { byPartial[h, default: []].append(f) }
            }
            for sub in byPartial.values where sub.count > 1 {
                var byFull: [String: [(URL, URLResourceValues)]] = [:]
                if fileSize <= Int64(partialLimit) {
                    byFull["same"] = sub
                } else {
                    for f in sub {
                        if let h = hash(f.0, limit: nil) { byFull[h, default: []].append(f) }
                    }
                }
                for copies in byFull.values where copies.count > 1 {
                    groupID += 1
                    let ordered = copies.sorted {
                        ($0.1.contentModificationDate ?? .distantPast) < ($1.1.contentModificationDate ?? .distantPast)
                    }
                    for (i, f) in ordered.enumerated() {
                        var item = makeItem(f.0, f.1)
                        item.group = groupID
                        item.isKeeper = i == 0
                        item.note = i == 0
                            ? "Group \(groupID) · oldest of \(ordered.count) copies (suggested keep)"
                            : "Group \(groupID) · extra copy \(i) of \(ordered.count - 1)"
                        results.append(item)
                    }
                }
            }
        }
        return results
    }

    private static func hash(_ url: URL, limit: Int?) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var remaining = limit ?? Int.max
        while remaining > 0 {
            if Task.isCancelled { return nil }
            let chunk = min(1 << 20, remaining)
            let data: Data? = autoreleasepool { try? handle.read(upToCount: chunk) }
            guard let data, !data.isEmpty else { break }
            hasher.update(data: data)
            remaining -= data.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
