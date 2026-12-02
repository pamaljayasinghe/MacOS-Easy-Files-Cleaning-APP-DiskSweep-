import SwiftUI

enum SortKey: String, CaseIterable, Identifiable {
    case size = "Largest first"
    case oldest = "Oldest first"
    case newest = "Newest first"
    case name = "Name"
    case kind = "Kind"
    var id: String { rawValue }
}

/// Shared screen for every scan: filters, list with checkboxes, hover preview, review & clean.
struct FileBrowserView<Controls: View>: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject var section: ScanSection
    let title: String
    let subtitle: String
    let emptyHint: String
    let scan: () -> Void
    let extraFilter: (FileItem) -> Bool
    let controls: Controls

    @State private var category: FileCategory?
    @State private var search = ""
    @State private var sort: SortKey = .size
    @State private var showReview = false
    @State private var resultMessage: String?

    init(section: ScanSection, title: String, subtitle: String, emptyHint: String,
         scan: @escaping () -> Void, extraFilter: @escaping (FileItem) -> Bool = { _ in true },
         @ViewBuilder controls: () -> Controls) {
        self.section = section
        self.title = title
        self.subtitle = subtitle
        self.emptyHint = emptyHint
        self.scan = scan
        self.extraFilter = extraFilter
        self.controls = controls()
    }

    var body: some View {
        let pool = section.items.filter(extraFilter)
        let visible = filterAndSort(pool)

        VStack(spacing: 0) {
            header
            if section.isScanning || !section.status.isEmpty { statusLine }
            if let error = section.errorMessage { errorBanner(error) }
            if !section.items.isEmpty {
                CategoryChips(items: pool, selected: $category)
                    .padding(.bottom, 8)
                toolbar(visible: visible, pool: pool)
            }
            Divider()
            HStack(spacing: 0) {
                content(visible)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                PreviewPane(hover: section.hover)
                    .frame(width: 310)
            }
            Divider()
            footer
        }
        .navigationTitle(title)
        .sheet(isPresented: $showReview) {
            ReviewSheet(section: section) { permanently in
                Task { @MainActor in
                    let outcome = await store.clean(section, permanently: permanently)
                    resultMessage = outcome.summary(permanently: permanently)
                }
            }
        }
        .alert("Clean finished", isPresented: Binding(get: { resultMessage != nil },
                                                      set: { if !$0 { resultMessage = nil } })) {
            Button("OK") { }
        } message: {
            Text(resultMessage ?? "")
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            controls
            if section.isScanning {
                Button("Stop") { section.cancel() }
            } else {
                Button(action: scan) {
                    Label(section.hasScanned ? "Rescan" : "Scan", systemImage: "magnifyingglass")
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            if section.isScanning { ProgressView().controlSize(.small) }
            Text(section.status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.lock.fill").foregroundStyle(.orange)
            Text(message).font(.callout)
            Spacer()
            Button("Open Privacy Settings") { Actions.openFullDiskAccessSettings() }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
        .padding(.horizontal, 18)
        .padding(.bottom, 8)
    }

    private func toolbar(visible: [FileItem], pool: [FileItem]) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter by name or path", text: $search).textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor)))
            .frame(maxWidth: 300)

            Picker("Sort", selection: $sort) {
                ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 190)

            Spacer()

            Menu {
                Button("Select All Shown (\(visible.count))") { section.select(visible) }
                let kinds = FileCategory.allCases.filter { c in pool.contains { $0.category == c } }
                if kinds.count > 1 {
                    Section("Select every…") {
                        ForEach(kinds) { c in
                            let matching = pool.filter { $0.category == c }
                            Button("\(c.rawValue) (\(matching.count) · \(matching.reduce(0) { $0 + $1.size }.bytes))") {
                                section.select(matching)
                            }
                        }
                    }
                }
                if section.kind == .junk {
                    Button("Select Safe Items Only") { section.select(pool.filter { !$0.risky }) }
                }
                if section.kind == .duplicates {
                    Button("Select Extra Copies (keep oldest of each)") { section.select(pool.filter { !$0.isKeeper }) }
                }
                if section.kind == .downloads {
                    Button("Select Installers & Archives") {
                        section.select(pool.filter { $0.category == .installers || $0.category == .archives })
                    }
                }
                Divider()
                Button("Invert Selection (shown)") { section.invert(visible) }
                Button("Deselect All") { section.selection.removeAll() }
            } label: {
                Label("Select", systemImage: "checklist")
            }
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private func content(_ visible: [FileItem]) -> some View {
        if section.items.isEmpty {
            VStack(spacing: 14) {
                if section.isScanning {
                    ProgressView().controlSize(.large)
                    Text("Scanning…").font(.title3)
                } else if section.hasScanned && section.errorMessage == nil {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 46)).foregroundStyle(.green)
                    Text("Nothing to clean here").font(.title3)
                } else {
                    Image(systemName: "sparkle.magnifyingglass").font(.system(size: 46)).foregroundStyle(.secondary)
                    Text(emptyHint).multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 360)
                    Button(action: scan) { Label("Scan Now", systemImage: "magnifyingglass") }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
            .padding()
        } else if visible.isEmpty {
            Text("No items match the current filter.").foregroundStyle(.secondary)
        } else {
            List {
                ForEach(visible) { item in
                    FileRow(item: item,
                            isSelected: section.selection.contains(item.id),
                            toggle: { section.toggle(item) },
                            hover: { section.hover.item = item })
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if section.isCleaning {
                ProgressView().controlSize(.small)
                Text("Cleaning…")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("\(section.selection.count) selected").font(.headline)
                Text(section.selectedSize.bytes).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
            if section.hasScanned {
                Text("\(section.items.count) items · \(section.totalSize.bytes) found")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button {
                showReview = true
            } label: {
                Label("Review & Clean…", systemImage: "trash")
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(section.selection.isEmpty || section.isCleaning || section.isScanning)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: Filtering

    private func filterAndSort(_ pool: [FileItem]) -> [FileItem] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = pool.filter { item in
            (category == nil || item.category == category)
                && (q.isEmpty || item.title.lowercased().contains(q) || item.url.path.lowercased().contains(q))
        }
        let key = sort
        return filtered.sorted { a, b in
            switch key {
            case .size:
                if a.size != b.size { return a.size > b.size }
            case .oldest:
                let da = a.date ?? .distantFuture, db = b.date ?? .distantFuture
                if da != db { return da < db }
            case .newest:
                let da = a.date ?? .distantPast, db = b.date ?? .distantPast
                if da != db { return da > db }
            case .name:
                let c = a.title.localizedStandardCompare(b.title)
                if c != .orderedSame { return c == .orderedAscending }
            case .kind:
                if a.category != b.category { return a.category.rawValue < b.category.rawValue }
                if a.size != b.size { return a.size > b.size }
            }
            if (a.group ?? 0) != (b.group ?? 0) { return (a.group ?? 0) < (b.group ?? 0) }
            if a.isKeeper != b.isKeeper { return a.isKeeper }
            return a.url.path < b.url.path
        }
    }
}

// MARK: - Row

struct FileRow: View {
    let item: FileItem
    let isSelected: Bool
    let toggle: () -> Void
    let hover: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in toggle() }))
                .labelsHidden()
                .toggleStyle(.checkbox)
            ThumbnailView(url: item.url, side: 36)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(item.title).lineLimit(1).truncationMode(.middle)
                    if item.risky {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help("Check before deleting")
                    }
                    if item.isKeeper {
                        Text("KEEP").font(.caption2.bold()).padding(.horizontal, 4)
                            .background(Capsule().fill(Color.green.opacity(0.2)))
                    }
                }
                Text([item.note, item.parentPath].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Label(item.category.rawValue, systemImage: item.category.symbol)
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(item.category.color)
                .frame(width: 125, alignment: .leading)
            Text(item.date?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .trailing)
            Text(item.size.bytes)
                .font(.body.monospacedDigit().weight(.semibold))
                .frame(width: 82, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .onHover { inside in if inside { hover() } }
        .contextMenu {
            Button("Show in Finder") { Actions.reveal(item.url) }
            Button("Quick Look") { Actions.quickLook(item.url) }
            Button("Open") { Actions.open(item.url) }
            Divider()
            Button("Copy Path") { Actions.copyPath(item.url) }
        }
    }
}

// MARK: - Category chips

struct CategoryChips: View {
    let items: [FileItem]
    @Binding var selected: FileCategory?

    var body: some View {
        let stats = FileCategory.allCases.compactMap { c -> (cat: FileCategory, count: Int, size: Int64)? in
            let matching = items.filter { $0.category == c }
            return matching.isEmpty ? nil : (c, matching.count, matching.reduce(0) { $0 + $1.size })
        }
        let total = items.reduce(0) { $0 + $1.size }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "All", symbol: "square.grid.2x2", color: .accentColor,
                     detail: "\(items.count) · \(total.bytes)", isOn: selected == nil) { selected = nil }
                ForEach(stats, id: \.cat) { s in
                    Chip(title: s.cat.rawValue, symbol: s.cat.symbol, color: s.cat.color,
                         detail: "\(s.count) · \(s.size.bytes)", isOn: selected == s.cat) {
                        selected = selected == s.cat ? nil : s.cat
                    }
                }
            }
            .padding(.horizontal, 18)
        }
    }
}

private struct Chip: View {
    let title: String
    let symbol: String
    let color: Color
    let detail: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.callout.weight(.medium))
                    Text(detail).font(.caption2).opacity(0.8)
                }
            }
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9).fill(isOn ? color : color.opacity(0.13)))
        }
        .buttonStyle(.plain)
    }
}
