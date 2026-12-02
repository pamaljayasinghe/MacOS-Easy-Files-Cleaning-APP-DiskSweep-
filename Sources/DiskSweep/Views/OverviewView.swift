import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var large: ScanSection
    @ObservedObject var downloads: ScanSection
    @ObservedObject var junk: ScanSection
    @ObservedObject var duplicates: ScanSection
    @Binding var pane: Pane?

    private var anyScanning: Bool { large.isScanning || downloads.isScanning || junk.isScanning }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                DiskCard(disk: store.disk) { store.refreshDisk() }

                HStack(spacing: 14) {
                    Button {
                        store.smartScan()
                    } label: {
                        Label(anyScanning ? "Scanning…" : "Smart Scan", systemImage: "sparkle.magnifyingglass")
                            .font(.headline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(anyScanning)

                    Text("Scans large files, your Downloads folder and caches together. Nothing is deleted until you review and confirm.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
                    SectionCard(section: large, pane: .large, color: .purple,
                                blurb: "Find videos, disk images and other big files.",
                                scan: store.scanLarge) { pane = .large }
                    SectionCard(section: downloads, pane: .downloads, color: .blue,
                                blurb: "Old installers, archives and media in Downloads.",
                                scan: store.scanDownloads) { pane = .downloads }
                    SectionCard(section: junk, pane: .junk, color: .gray,
                                blurb: "App caches, logs, developer junk and the Trash.",
                                scan: store.scanJunk) { pane = .junk }
                    SectionCard(section: duplicates, pane: .duplicates, color: .orange,
                                blurb: "Identical files stored more than once.",
                                scan: store.scanDuplicates) { pane = .duplicates }
                }

                if !large.items.isEmpty || !downloads.items.isEmpty {
                    CategoryBreakdown(items: large.items.isEmpty ? downloads.items : large.items,
                                      title: large.items.isEmpty ? "What's in Downloads" : "What's using space (large files)")
                }

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "lock.shield")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Seeing empty results for Trash, Mail or backups?").font(.headline)
                        Text("Some folders are protected by macOS. Add DiskSweep under System Settings › Privacy & Security › Full Disk Access, then rescan.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Open Full Disk Access Settings") { Actions.openFullDiskAccessSettings() }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color.blue.opacity(0.07)))
            }
            .padding(26)
        }
        .navigationTitle("Overview")
    }
}

private struct DiskCard: View {
    let disk: DiskInfo
    let refresh: () -> Void

    private var barColor: Color {
        disk.usedFraction > 0.9 ? .red : disk.usedFraction > 0.75 ? .orange : .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "internaldrive.fill").font(.title).foregroundStyle(.secondary)
                VStack(alignment: .leading) {
                    Text(disk.name).font(.title3.weight(.semibold))
                    Text("\(disk.free.bytes) available of \(disk.total.bytes)")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                    .help("Refresh disk usage")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(LinearGradient(colors: [barColor.opacity(0.75), barColor], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * disk.usedFraction))
                }
            }
            .frame(height: 18)
            HStack {
                Text("Used \(disk.used.bytes) (\(Int(disk.usedFraction * 100))%)")
                Spacer()
                Text("Free \(disk.free.bytes)")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(nsColor: .separatorColor)))
    }
}

private struct SectionCard: View {
    @ObservedObject var section: ScanSection
    let pane: Pane
    let color: Color
    let blurb: String
    let scan: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: pane.symbol)
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.15)))
                Text(pane.rawValue).font(.headline)
                Spacer()
            }
            Group {
                if section.isScanning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(section.status).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(2).truncationMode(.middle)
                    }
                } else if section.hasScanned {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.totalSize.bytes).font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("\(section.items.count) items found").font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(blurb).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading)
            HStack {
                Button(section.hasScanned ? "Rescan" : "Scan", action: scan).disabled(section.isScanning)
                Spacer()
                Button("Review", action: open)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(nsColor: .separatorColor)))
    }
}

struct CategoryBreakdown: View {
    let items: [FileItem]
    let title: String

    var body: some View {
        let stats = FileCategory.allCases.compactMap { c -> (cat: FileCategory, size: Int64, count: Int)? in
            let matching = items.filter { $0.category == c }
            return matching.isEmpty ? nil : (c, matching.reduce(0) { $0 + $1.size }, matching.count)
        }.sorted { $0.size > $1.size }
        let total = max(1, stats.reduce(0) { $0 + $1.size })

        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(stats, id: \.cat) { s in
                        Rectangle()
                            .fill(s.cat.color)
                            .frame(width: geo.size.width * CGFloat(s.size) / CGFloat(total))
                    }
                }
            }
            .frame(height: 14)
            .clipShape(Capsule())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(stats, id: \.cat) { s in
                    HStack(spacing: 8) {
                        Circle().fill(s.cat.color).frame(width: 10, height: 10)
                        Text(s.cat.rawValue)
                        Text("\(s.size.bytes) · \(s.count)").foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(nsColor: .separatorColor)))
    }
}
