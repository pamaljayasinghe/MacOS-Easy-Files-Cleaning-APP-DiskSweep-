import SwiftUI

/// Shown before anything is removed: what, how big, warnings, and Trash vs permanent.
struct ReviewSheet: View {
    let items: [FileItem]
    let onConfirm: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var permanently = false
    @State private var askPermanent = false

    private var total: Int64 { items.reduce(0) { $0 + $1.size } }
    private var risky: [FileItem] { items.filter(\.risky) }
    private var forcedPermanent: [FileItem] { items.filter(\.permanentOnly) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Review before cleaning").font(.title2.bold())
                    Text("\(items.count) item(s) will be removed").foregroundStyle(.secondary)
                }
                Spacer()
                Text(total.bytes).font(.system(size: 30, weight: .bold, design: .rounded))
            }

            let kinds = FileCategory.allCases.compactMap { c -> (FileCategory, Int64)? in
                let s = items.filter { $0.category == c }.reduce(0) { $0 + $1.size }
                return s > 0 ? (c, s) : nil
            }
            HStack(spacing: 14) {
                ForEach(kinds, id: \.0) { k in
                    Label("\(k.0.rawValue) \(k.1.bytes)", systemImage: k.0.symbol)
                        .font(.caption)
                        .foregroundStyle(k.0.color)
                }
            }

            if !risky.isEmpty {
                warning(color: .orange, symbol: "exclamationmark.triangle.fill",
                        text: "\(risky.count) item(s) need a second look: " + risky.prefix(4).map(\.title).joined(separator: ", ")
                            + (risky.count > 4 ? "…" : ""))
            }
            if !forcedPermanent.isEmpty {
                warning(color: .red, symbol: "trash.slash.fill",
                        text: "Items already in the Trash are always deleted permanently.")
            }

            List(items.sorted { $0.size > $1.size }) { item in
                HStack(spacing: 10) {
                    ThumbnailView(url: item.url, side: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(1).truncationMode(.middle)
                        Text(item.contentsOnly ? "Contents of \(item.url.abbreviatedPath)" : item.parentPath)
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if item.risky {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text(item.size.bytes).monospacedDigit()
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(minHeight: 220)

            Picker("How to remove:", selection: $permanently) {
                Text("Move to Trash: you can restore them later (recommended)").tag(false)
                Text("Delete permanently: frees space now, cannot be undone").tag(true)
            }
            .pickerStyle(.radioGroup)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(permanently ? "Delete Permanently" : "Move to Trash") {
                    if permanently {
                        askPermanent = true
                    } else {
                        onConfirm(false)
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(permanently ? .red : .accentColor)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 660, height: 620)
        .alert("Permanently delete \(items.count) item(s)?", isPresented: $askPermanent) {
            Button("Delete \(total.bytes)", role: .destructive) {
                onConfirm(true)
                dismiss()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This cannot be undone.")
        }
    }

    private func warning(color: Color, symbol: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.callout)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.12)))
    }
}
