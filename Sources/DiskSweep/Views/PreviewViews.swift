import SwiftUI
import AppKit
import AVKit
import QuickLookThumbnailing

/// Caches Quick Look thumbnails (real image/video frames, or the file icon as a fallback).
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 600 }

    func image(for url: URL, side: CGFloat) async -> NSImage {
        let key = "\(url.path)#\(Int(side))" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: side, height: side),
                                                   scale: scale, representationTypes: .all)
        let image: NSImage
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            image = rep.nsImage
        } else {
            image = NSWorkspace.shared.icon(forFile: url.path)
        }
        cache.setObject(image, forKey: key)
        return image
    }
}

struct ThumbnailView: View {
    let url: URL
    let side: CGFloat
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
            }
        }
        .frame(width: side, height: side)
        .task(id: url) {
            image = await Thumbnails.shared.image(for: url, side: side)
        }
    }
}

/// Right-hand pane: big preview of whatever row the mouse is over.
struct PreviewPane: View {
    @ObservedObject var hover: HoverModel

    var body: some View {
        if let item = hover.item {
            ScrollView {
                PreviewDetails(item: item).id(item.id)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "eye").font(.system(size: 38)).foregroundStyle(.tertiary)
                Text("Hover over a file to preview it").foregroundStyle(.secondary)
                Text("Images and videos show a real preview here, so you know what you are deleting.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.tertiary)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PreviewDetails: View {
    let item: FileItem
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.05))
                if let player {
                    VideoPlayer(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    ThumbnailView(url: item.url, side: 270)
                    if item.category == .videos {
                        Button {
                            let p = AVPlayer(url: item.url)
                            p.isMuted = true
                            player = p
                            p.play()
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(.white, .black.opacity(0.5))
                        }
                        .buttonStyle(.plain)
                        .help("Play a muted preview")
                    }
                }
            }
            .frame(height: 270)

            Text(item.title)
                .font(.headline)
                .lineLimit(3)
                .textSelection(.enabled)
            Text(item.size.bytes)
                .font(.system(size: 24, weight: .bold, design: .rounded))

            VStack(alignment: .leading, spacing: 6) {
                info("Kind", item.category.rawValue)
                info("Date", item.date?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                info("Where", item.parentPath)
            }

            if let note = item.note {
                Text(note)
                    .font(.callout)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill((item.risky ? Color.orange : Color.blue).opacity(0.1)))
            }
            if item.risky {
                Label("Double-check before deleting this", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }

            HStack {
                Button("Show in Finder") { Actions.reveal(item.url) }
                Button("Quick Look") { Actions.quickLook(item.url) }
            }
            Button("Open with Default App") { Actions.open(item.url) }
        }
        .padding(16)
        .onDisappear { player?.pause() }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
            Text(value).lineLimit(3).truncationMode(.middle).textSelection(.enabled)
        }
        .font(.callout)
    }
}
