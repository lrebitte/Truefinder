// Fundo da janela do instalador .dmg do Truefinder (660x400, com versão @2x).
// Uso: swift dmg-background.swift <saida.png>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "fundo.png"
let width: CGFloat = 660, height: CGFloat = 400

func draw(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.interpolationQuality = .none

    // Fundo claro com faixa azul embaixo (cores do ícone 8 bits)
    NSGradient(starting: NSColor(red: 0.97, green: 0.98, blue: 1.0, alpha: 1),
               ending: NSColor(red: 0.90, green: 0.94, blue: 1.0, alpha: 1))!
        .draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)
    NSColor(red: 0.23, green: 0.36, blue: 0.79, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: 34).fill()
    NSColor(red: 0.25, green: 0.65, blue: 0.96, alpha: 1).setFill()
    NSRect(x: 0, y: 34, width: width, height: 4).fill()

    // Título
    let title = NSAttributedString(string: "Arraste o Truefinder para a pasta Aplicativos", attributes: [
        .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
        .foregroundColor: NSColor(red: 0.10, green: 0.11, blue: 0.17, alpha: 1),
    ])
    title.draw(at: NSPoint(x: (width - title.size().width) / 2, y: height - 62))

    // Seta em pixels (estilo 8 bits) entre o app (x≈170) e Aplicativos (x≈490), na altura dos ícones (y≈210 a partir de baixo)
    let px: CGFloat = 8
    NSColor(red: 0.23, green: 0.36, blue: 0.79, alpha: 1).setFill()
    let arrowY: CGFloat = 214, startX: CGFloat = 270, endX: CGFloat = 382
    var x = startX
    while x < endX { NSRect(x: x, y: arrowY - px / 2, width: px, height: px).fill(); x += px }   // haste
    for i in 0..<5 {                                                                             // ponta
        let cx = endX + CGFloat(i) * px
        let half = CGFloat(4 - i)
        NSRect(x: cx, y: arrowY - px / 2 - half * px, width: px, height: px * (2 * half + 1)).fill()
    }

    // Rodapé
    let foot = NSAttributedString(string: "truefinder.app", attributes: [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .foregroundColor: NSColor.white,
    ])
    foot.draw(at: NSPoint(x: (width - foot.size().width) / 2, y: 10))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// TIFF com 1x e 2x: o Finder escolhe a nitidez certa para a tela.
let image = NSImage(size: NSSize(width: width, height: height))
image.addRepresentation(draw(scale: 1))
image.addRepresentation(draw(scale: 2))
let path = out.hasSuffix(".png") ? String(out.dropLast(4)) + ".tiff" : out
try! image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(fileURLWithPath: path))
print(path)
