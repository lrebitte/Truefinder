import AVKit
import SwiftUI

/// Visualizador de fotos e vídeos dentro do Truefinder.
/// ← → passam, Esc fecha, +/− e duplo clique dão zoom, Espaço toca/pausa o vídeo.
struct MediaViewer: View {
    @ObservedObject var model: ExplorerModel
    let url: URL

    @State private var zoom: CGFloat = 1
    @State private var baseZoom: CGFloat = 1
    @State private var showFilmstrip = true
    @FocusState private var focused: Bool

    private var items: [URL] { model.viewerItems }
    private var index: Int { items.firstIndex(of: url) ?? 0 }

    var body: some View {
        ZStack {
            Color.black.opacity(0.94)

            VStack(spacing: 0) {
                topBar
                ZStack {
                    content
                        .id(url)
                    navigationArrows
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showFilmstrip && items.count > 1 {
                    filmstrip
                }
            }
        }
        .foregroundStyle(.white)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onChange(of: url) { _, _ in resetZoom() }
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onKeyPress(.escape) { model.closeViewer(); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "+=")) { _ in setZoom(zoom * 1.25); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "-")) { _ in setZoom(zoom / 1.25); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "0")) { _ in resetZoom(); return .handled }
        .onExitCommand { model.closeViewer() }
    }

    // MARK: Conteúdo

    @ViewBuilder
    private var content: some View {
        if Media.isVideo(url) {
            VideoView(url: url)
                .padding(20)
        } else {
            ZoomableImage(url: url, zoom: zoom)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in setZoom(baseZoom * value.magnification, commit: false) }
                        .onEnded { _ in baseZoom = zoom }
                )
                .onTapGesture(count: 2) { zoom > 1.01 ? resetZoom() : setZoom(2) }
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { model.closeViewer() } label: {
                Label("Voltar", systemImage: "chevron.left")
            }
            .help("Fechar o visualizador (Esc)")

            Text(url.lastPathComponent)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(index + 1) de \(items.count)")
                .foregroundStyle(.white.opacity(0.6))

            Spacer()

            if !Media.isVideo(url) {
                Button { setZoom(zoom / 1.25) } label: { Image(systemName: "minus.magnifyingglass") }
                    .help("Diminuir zoom (−)")
                Text("\(Int((zoom * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(width: 48)
                    .onTapGesture { resetZoom() }
                    .help("Ajustar à janela (0)")
                Button { setZoom(zoom * 1.25) } label: { Image(systemName: "plus.magnifyingglass") }
                    .help("Aumentar zoom (+)")
                Divider().frame(height: 18).overlay(.white.opacity(0.3))
            }
            Button { showFilmstrip.toggle() } label: { Image(systemName: "photo.stack") }
                .help("Mostrar ou ocultar miniaturas")
            Button { model.showProperties([url]) } label: { Image(systemName: "info.circle") }
                .help("Propriedades")
            Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.forward.app") }
                .help("Abrir no app padrão")
            Button { model.trash([url]); stepAfterDelete() } label: { Image(systemName: "trash") }
                .help("Excluir (vai para a Lixeira)")
        }
        .buttonStyle(ViewerButtonStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.black.opacity(0.35))
    }

    private var navigationArrows: some View {
        HStack {
            arrow("chevron.left", enabled: index > 0) { step(-1) }
            Spacer()
            arrow("chevron.right", enabled: index < items.count - 1) { step(1) }
        }
        .padding(.horizontal, 16)
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .frame(width: 44, height: 64)
                .background(Circle().fill(.black.opacity(0.35)).frame(width: 44, height: 44))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 0.9 : 0)
        .disabled(!enabled)
    }

    private var filmstrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(items, id: \.self) { item in
                        FilmstripCell(url: item, selected: item == url)
                            .id(item)
                            .onTapGesture { model.viewerURL = item }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .frame(height: 76)
            .background(.black.opacity(0.35))
            .onAppear { proxy.scrollTo(url, anchor: .center) }
            .onChange(of: url) { _, new in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(new, anchor: .center) }
            }
        }
    }

    // MARK: Ações

    private func step(_ delta: Int) {
        let next = index + delta
        guard items.indices.contains(next) else { NSSound.beep(); return }
        model.viewerURL = items[next]
    }

    private func stepAfterDelete() {
        let remaining = items.filter { $0 != url }
        guard !remaining.isEmpty else { model.closeViewer(); return }
        model.viewerURL = remaining[min(index, remaining.count - 1)]
    }

    private func setZoom(_ value: CGFloat, commit: Bool = true) {
        zoom = min(max(value, 0.1), 16)
        if commit { baseZoom = zoom }
    }

    private func resetZoom() {
        zoom = 1
        baseZoom = 1
    }
}

/// Foto ajustada à tela; com zoom, dá para arrastar/rolar.
private struct ZoomableImage: View {
    let url: URL
    let zoom: CGFloat
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geo in
            if let image {
                let fit = fitSize(image.size, in: geo.size)
                ScrollView([.horizontal, .vertical], showsIndicators: zoom > 1.01) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: fit.width * zoom, height: fit.height * zoom)
                        .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                }
                .scrollDisabled(zoom <= 1.01)
            } else if failed {
                ContentUnavailableView("Não foi possível abrir esta imagem", systemImage: "photo.badge.exclamationmark")
                    .frame(width: geo.size.width, height: geo.size.height)
            } else {
                ProgressView()
                    .controlSize(.large)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .task(id: url) {
            image = await ThumbnailCache.shared.cached(url, size: 2048)
            if image == nil {
                // Carrega a imagem inteira fora da thread principal (fotos grandes, AVIF, HEIC, WebP…).
                let loaded = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: url) }.value
                image = loaded
                failed = loaded == nil
            }
        }
    }

    private func fitSize(_ size: CGSize, in box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return box }
        let padded = CGSize(width: max(box.width - 40, 50), height: max(box.height - 40, 50))
        // Não amplia fotos pequenas além do tamanho real ao ajustar.
        let scale = min(padded.width / size.width, padded.height / size.height, 1)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// Player de vídeo com os controles do macOS (play, tempo, volume, tela cheia, PiP).
private struct VideoView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.allowsPictureInPicturePlayback = true
        view.player = AVPlayer(url: url)
        view.player?.play()
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if (view.player?.currentItem?.asset as? AVURLAsset)?.url != url {
            view.player?.pause()
            view.player = AVPlayer(url: url)
            view.player?.play()
        }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

private struct FilmstripCell: View {
    let url: URL
    let selected: Bool
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.08))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: Media.isVideo(url) ? "film" : "photo").foregroundStyle(.white.opacity(0.5))
            }
            if Media.isVideo(url) {
                Image(systemName: "play.fill").font(.system(size: 12)).shadow(radius: 2)
            }
        }
        .frame(width: 80, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
        .opacity(selected ? 1 : 0.7)
        .contentShape(Rectangle())
        .task(id: url) { image = await ThumbnailCache.shared.load(url, size: 120) }
    }
}

private struct ViewerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(configuration.isPressed ? 0.25 : 0.1)))
            .contentShape(Rectangle())
    }
}
