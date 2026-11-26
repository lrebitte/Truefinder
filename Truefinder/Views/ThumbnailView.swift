import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Tipos de mídia que o visualizador interno abre.
enum Media {
    static func isImage(_ url: URL) -> Bool { type(url)?.conforms(to: .image) ?? false }
    static func isVideo(_ url: URL) -> Bool {
        guard let t = type(url) else { return false }
        return t.conforms(to: .movie) || t.conforms(to: .video)
    }
    static func isMedia(_ url: URL) -> Bool { isImage(url) || isVideo(url) }

    private static func type(_ url: URL) -> UTType? {
        UTType(filenameExtension: url.pathExtension.lowercased())
    }
}

/// Cache das miniaturas geradas pelo Quick Look.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    init() { cache.countLimit = 1500 }

    private func key(_ url: URL, _ size: CGFloat) -> NSString {
        "\(url.path)#\(Int(size))" as NSString
    }

    func cached(_ url: URL, size: CGFloat) -> NSImage? {
        cache.object(forKey: key(url, size))
    }

    func load(_ url: URL, size: CGFloat) async -> NSImage? {
        if let image = cached(url, size: size) { return image }
        let request = QLThumbnailGenerator.Request(fileAt: url,
                                                   size: CGSize(width: size, height: size),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                   representationTypes: .thumbnail)
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let image = representation.nsImage
        cache.setObject(image, forKey: key(url, size))
        return image
    }
}

/// Miniatura real do arquivo (fotos, vídeos, PDFs…). Enquanto carrega, mostra o ícone.
struct ThumbnailView: View {
    let item: FileItem
    let size: CGFloat
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                if Media.isVideo(item.url) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: max(14, size * 0.28)))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.45))
                }
            } else {
                FileIconView(item: item, size: size)
            }
        }
        .frame(width: size, height: size)
        .task(id: item.url) {
            if item.isDirectory { return }
            image = ThumbnailCache.shared.cached(item.url, size: size)
            if image == nil { image = await ThumbnailCache.shared.load(item.url, size: size) }
        }
    }
}
