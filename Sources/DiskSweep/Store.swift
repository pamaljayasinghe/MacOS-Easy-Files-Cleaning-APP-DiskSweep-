import SwiftUI
import AppKit

/// Holds the item under the mouse. Kept separate so hovering only redraws the preview pane.
@MainActor
final class HoverModel: ObservableObject {
    @Published var item: FileItem?
}

/// One scan result list (Large Files, Downloads, Junk, Duplicates).
@MainActor
final class ScanSection: ObservableObject {
    enum Kind { case largeFiles, downloads, junk, duplicates }

    let kind: Kind
    let hover = HoverModel()
    @Published var items: [FileItem] = []
    @Published var selection: Set<String> = []
    @Published var isScanning = false
    @Published var isCleaning = false
    @Published var hasScanned = false
    @Published var status = ""
    @Published var errorMessage: String?

    private var scanTask: Task<Result<[FileItem], Error>, Never>?

    init(kind: Kind) { self.kind = kind }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedItems: [FileItem] { items.filter { selection.contains($0.id) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func run(_ work: @escaping @Sendable (@escaping Scanner.Progress) throws -> [FileItem]) {
        scanTask?.cancel()
        isScanning = true
        errorMessage = nil
        status = "Starting scan…"
        selection.removeAll()
        hover.item = nil

        let progress: Scanner.Progress = { [weak self] message in
            Task { @MainActor in
                guard let self, self.isScanning else { return }
                self.status = message
            }
        }
        let task = Task.detached(priority: .userInitiated) { () -> Result<[FileItem], Error> in
            do { return .success(try work(progress)) } catch { return .failure(error) }
        }
        scanTask = task

        Task { [weak self] in
            let result = await task.value
            guard let self, self.scanTask == task else { return }
            self.isScanning = false
            self.hasScanned = true
            switch result {
            case .success(let found):
                self.items = found
                self.status = task.isCancelled
                    ? "Stopped — showing the \(found.count) items found so far"
                    : "Found \(found.count) items · \(self.totalSize.bytes)"
            case .failure(let error):
                self.items = []
                self.status = ""
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func cancel() {
        scanTask?.cancel()
        status = "Stopping…"
    }

    // MARK: Selection

    func toggle(_ item: FileItem) {
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    /// Bulk selection never ticks a duplicate's suggested "KEEP" copy (tick it by hand if you really mean to).
    func select(_ list: [FileItem]) { selection.formUnion(list.filter { !$0.isKeeper }.map(\.id)) }

    func invert(_ list: [FileItem]) {
        for item in list {
            if selection.contains(item.id) { selection.remove(item.id) }
            else if !item.isKeeper { selection.insert(item.id) }
        }
    }

    /// Duplicate groups where every copy is selected (nothing would be left).
    var fullySelectedGroups: [Int] {
        let grouped = Dictionary(grouping: items.filter { $0.group != nil }, by: { $0.group! })
        return grouped.filter { $0.value.allSatisfy { selection.contains($0.id) } }.keys.sorted()
    }

    /// Unticks one copy (the KEEP one if present) in every fully-selected duplicate group.
    func keepOneCopyPerGroup() {
        for g in fullySelectedGroups {
            let copies = items.filter { $0.group == g }
            if let keep = copies.first(where: \.isKeeper) ?? copies.first { selection.remove(keep.id) }
        }
    }

    // MARK: Cleaning

    func clean(permanently: Bool) async -> Cleaner.Outcome {
        let targets = selectedItems
        isCleaning = true
        let outcome = await Task.detached(priority: .userInitiated) {
            Cleaner.clean(targets, permanently: permanently)
        }.value
        isCleaning = false
        for (id, size) in outcome.updatedSizes {
            if let i = items.firstIndex(where: { $0.id == id }) { items[i].size = size }
        }
        forget(outcome.removed)
        return outcome
    }

    /// Drops items that were deleted (also anything inside a deleted folder).
    func forget(_ paths: Set<String>) {
        guard !paths.isEmpty else { return }
        items.removeAll { item in
            paths.contains(item.id) || paths.contains { item.id.hasPrefix($0 + "/") }
        }
        selection.formIntersection(Set(items.map(\.id)))
        if let h = hover.item, !items.contains(where: { $0.id == h.id }) { hover.item = nil }
    }
}

@MainActor
final class AppStore: ObservableObject {
    let large = ScanSection(kind: .largeFiles)
    let downloads = ScanSection(kind: .downloads)
    let junk = ScanSection(kind: .junk)
    let duplicates = ScanSection(kind: .duplicates)

    @Published var disk = DiskInfo.current()

    // Large-file options
    @Published var largeRoot: URL = Scanner.home
    @Published var minLargeSize: Int64 = 100 * .mb
    @Published var includeLibrary = false

    // Duplicate options
    @Published var duplicateRoot: URL = Scanner.home
    @Published var duplicateMinSize: Int64 = 1 * .mb

    var sections: [ScanSection] { [large, downloads, junk, duplicates] }

    func scanLarge() {
        let root = largeRoot, minSize = minLargeSize, lib = includeLibrary
        large.run { progress in
            Scanner.scanLargeFiles(root: root, minSize: minSize, includeLibrary: lib, progress: progress)
        }
    }

    func scanDownloads() {
        downloads.run { progress in try Scanner.scanTopLevel(Scanner.downloads, progress: progress) }
    }

    func scanJunk() {
        junk.run { progress in Scanner.scanJunk(progress: progress) }
    }

    func scanDuplicates() {
        let root = duplicateRoot, minSize = duplicateMinSize, lib = includeLibrary
        duplicates.run { progress in
            Scanner.scanDuplicates(root: root, minSize: minSize, includeLibrary: lib, progress: progress)
        }
    }

    /// One click: large files + Downloads + caches.
    func smartScan() {
        refreshDisk()
        scanLarge()
        scanDownloads()
        scanJunk()
    }

    func refreshDisk() { disk = DiskInfo.current() }

    func clean(_ section: ScanSection, permanently: Bool) async -> Cleaner.Outcome {
        let outcome = await section.clean(permanently: permanently)
        for other in sections where other !== section { other.forget(outcome.removed) }
        refreshDisk()
        return outcome
    }
}

enum Actions {
    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func quickLook(_ url: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        p.arguments = ["-p", url.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    static func copyPath(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    static func chooseFolder(start: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = start
        panel.prompt = "Scan This Folder"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
