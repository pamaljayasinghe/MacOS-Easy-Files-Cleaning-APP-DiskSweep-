import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension Int64 {
    static let kb: Int64 = 1_000
    static let mb: Int64 = 1_000_000
    static let gb: Int64 = 1_000_000_000

    /// Human readable size, e.g. "1.2 GB".
    var bytes: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

extension URL {
    /// Path with the home folder shown as "~".
    var abbreviatedPath: String { (path as NSString).abbreviatingWithTildeInPath }
}

enum FileCategory: String, CaseIterable, Identifiable, Sendable {
    case images = "Images"
    case videos = "Videos"
    case audio = "Audio"
    case documents = "Documents"
    case archives = "Archives"
    case installers = "Installers & Apps"
    case developer = "Developer"
    case caches = "Caches & Logs"
    case folders = "Folders"
    case other = "Other"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .images: return "photo"
        case .videos: return "film"
        case .audio: return "music.note"
        case .documents: return "doc.text"
        case .archives: return "archivebox"
        case .installers: return "shippingbox"
        case .developer: return "hammer"
        case .caches: return "internaldrive"
        case .folders: return "folder"
        case .other: return "doc"
        }
    }

    var color: Color {
        switch self {
        case .images: return .pink
        case .videos: return .purple
        case .audio: return .orange
        case .documents: return .blue
        case .archives: return .brown
        case .installers: return .teal
        case .developer: return .indigo
        case .caches: return .gray
        case .folders: return .cyan
        case .other: return .secondary
        }
    }

    private static let installerExts: Set<String> = ["dmg", "pkg", "mpkg", "iso", "app", "xip", "ipa", "apk", "exe", "msi"]
    private static let archiveExts: Set<String> = ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "zst", "lz4"]
    private static let developerExts: Set<String> = ["o", "a", "dylib", "jar", "class", "pyc", "wasm", "unitypackage", "xcarchive", "pdb", "obj", "node"]
    private static let documentExts: Set<String> = ["doc", "docx", "pages", "key", "numbers", "xls", "xlsx", "ppt", "pptx", "odt", "epub", "pdf", "rtf"]
    private static let logExts: Set<String> = ["log", "crash", "ips", "diag"]

    static func classify(_ url: URL, isDirectory: Bool, isPackage: Bool) -> FileCategory {
        let ext = url.pathExtension.lowercased()
        if installerExts.contains(ext) { return .installers }
        if isDirectory && !isPackage { return .folders }
        if ext.isEmpty { return .other }
        if archiveExts.contains(ext) { return .archives }
        if developerExts.contains(ext) { return .developer }
        if documentExts.contains(ext) { return .documents }
        if logExts.contains(ext) { return .caches }
        guard let type = UTType(filenameExtension: ext) else { return .other }
        if type.conforms(to: .image) { return .images }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .movie) || type.conforms(to: .audiovisualContent) { return .videos }
        if type.conforms(to: .archive) { return .archives }
        if type.conforms(to: .diskImage) || type.conforms(to: .application) { return .installers }
        if type.conforms(to: .sourceCode) { return .developer }
        if type.conforms(to: .pdf) || type.conforms(to: .text) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet) { return .documents }
        return .other
    }
}

struct FileItem: Identifiable, Hashable, Sendable {
    let url: URL
    var size: Int64
    let category: FileCategory
    /// Modification date (or "date added" for Downloads).
    let date: Date?
    let isDirectory: Bool
    /// Display name (defaults to the file name).
    var title: String
    /// Short explanation shown under the name.
    var note: String?
    /// Duplicate group number.
    var group: Int?
    /// For duplicates: the copy we suggest keeping.
    var isKeeper = false
    /// Only remove what is inside the folder, keep the folder itself.
    var contentsOnly = false
    /// Can only be deleted permanently (e.g. items already in the Trash).
    var permanentOnly = false
    /// Needs a second look before deleting.
    var risky = false

    var id: String { url.path }
    var parentPath: String { url.deletingLastPathComponent().abbreviatedPath }

    init(url: URL, size: Int64, category: FileCategory, date: Date?, isDirectory: Bool, title: String? = nil) {
        self.url = url
        self.size = size
        self.category = category
        self.date = date
        self.isDirectory = isDirectory
        self.title = title ?? url.lastPathComponent
    }
}

struct DiskInfo {
    var name = "Macintosh HD"
    var total: Int64 = 0
    var free: Int64 = 0
    var used: Int64 { max(0, total - free) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DiskInfo {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey, .volumeLocalizedNameKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys) else { return DiskInfo() }
        let total = Int64(v.volumeTotalCapacity ?? 0)
        let free = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
        return DiskInfo(name: v.volumeLocalizedName ?? "Macintosh HD", total: total, free: free)
    }
}
