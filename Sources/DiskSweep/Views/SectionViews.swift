import SwiftUI

private let largeSizeOptions: [Int64] = [10 * .mb, 50 * .mb, 100 * .mb, 250 * .mb, 500 * .mb, 1 * .gb]
private let duplicateSizeOptions: [Int64] = [100 * .kb, 1 * .mb, 10 * .mb, 100 * .mb]

struct LargeFilesView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        FileBrowserView(section: store.large,
                        title: "Large Files",
                        subtitle: "Biggest files in \(store.largeRoot.abbreviatedPath)",
                        emptyHint: "Find videos, disk images, archives and other big files that take up space.",
                        scan: store.scanLarge) {
            Picker("Bigger than", selection: $store.minLargeSize) {
                ForEach(largeSizeOptions, id: \.self) { Text($0.bytes).tag($0) }
            }
            .frame(width: 180)
            Toggle("Include ~/Library", isOn: $store.includeLibrary)
                .toggleStyle(.checkbox)
                .help("Also look inside app data. Items there are marked with a warning.")
            Button {
                if let url = Actions.chooseFolder(start: store.largeRoot) { store.largeRoot = url }
            } label: {
                Label("Folder…", systemImage: "folder")
            }
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var olderThanDays = 0

    var body: some View {
        let days = olderThanDays
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        FileBrowserView(section: store.downloads,
                        title: "Downloads",
                        subtitle: "Everything in ~/Downloads. Folders are measured as a whole.",
                        emptyHint: "See what piled up in Downloads: installers, zips, videos, images.",
                        scan: store.scanDownloads,
                        extraFilter: { days == 0 || ($0.date ?? .distantPast) < cutoff }) {
            Picker("Added", selection: $olderThanDays) {
                Text("Any time").tag(0)
                Text("Over 1 week ago").tag(7)
                Text("Over 1 month ago").tag(30)
                Text("Over 3 months ago").tag(90)
                Text("Over 1 year ago").tag(365)
            }
            .frame(width: 220)
        }
    }
}

struct JunkView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        FileBrowserView(section: store.junk,
                        title: "Caches & Junk",
                        subtitle: "App caches, logs, developer build files and the Trash. Apps recreate caches when needed.",
                        emptyHint: "Find caches, logs, Xcode/npm/Gradle leftovers and Trash contents that are safe to clear.",
                        scan: store.scanJunk) {
            Button {
                Actions.openFullDiskAccessSettings()
            } label: {
                Label("Full Disk Access…", systemImage: "lock.shield")
            }
            .help("Needed to measure the Trash, Mail and device backups")
        }
    }
}

struct DuplicatesView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        FileBrowserView(section: store.duplicates,
                        title: "Duplicates",
                        subtitle: "Files with identical content in \(store.duplicateRoot.abbreviatedPath)",
                        emptyHint: "Find identical files (compared by content, not just name). The oldest copy is marked KEEP.",
                        scan: store.scanDuplicates) {
            Picker("Bigger than", selection: $store.duplicateMinSize) {
                ForEach(duplicateSizeOptions, id: \.self) { Text($0.bytes).tag($0) }
            }
            .frame(width: 180)
            Button {
                if let url = Actions.chooseFolder(start: store.duplicateRoot) { store.duplicateRoot = url }
            } label: {
                Label("Folder…", systemImage: "folder")
            }
        }
    }
}
