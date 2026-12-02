import SwiftUI

enum Pane: String, CaseIterable, Identifiable, Hashable {
    case overview = "Overview"
    case large = "Large Files"
    case downloads = "Downloads"
    case junk = "Caches & Junk"
    case duplicates = "Duplicates"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .large: return "externaldrive.fill.badge.exclamationmark"
        case .downloads: return "arrow.down.circle"
        case .junk: return "trash.circle"
        case .duplicates: return "doc.on.doc"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: AppStore
    @State private var pane: Pane? = .overview

    private func section(for pane: Pane) -> ScanSection? {
        switch pane {
        case .overview: return nil
        case .large: return store.large
        case .downloads: return store.downloads
        case .junk: return store.junk
        case .duplicates: return store.duplicates
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                Section("DiskSweep") {
                    ForEach(Pane.allCases) { p in
                        if let s = section(for: p) {
                            SidebarRow(pane: p, section: s).tag(p)
                        } else {
                            Label(p.rawValue, systemImage: p.symbol).tag(p)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230)
        } detail: {
            switch pane ?? .overview {
            case .overview: OverviewView(large: store.large, downloads: store.downloads, junk: store.junk,
                                         duplicates: store.duplicates, pane: $pane)
            case .large: LargeFilesView()
            case .downloads: DownloadsView()
            case .junk: JunkView()
            case .duplicates: DuplicatesView()
            }
        }
    }
}

private struct SidebarRow: View {
    let pane: Pane
    @ObservedObject var section: ScanSection

    var body: some View {
        HStack {
            Label(pane.rawValue, systemImage: pane.symbol)
            Spacer()
            if section.isScanning {
                ProgressView().controlSize(.mini)
            } else if section.hasScanned {
                Text(section.totalSize.bytes)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}
