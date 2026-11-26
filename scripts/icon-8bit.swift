// Gera o ícone 8 bits do Truefinder (pixel art 32x32). Uso: cd scripts && swift icon-8bit.swift

import AppKit

// Paleta 8 bits (inspirada na "Sweetie 16")
let palette: [Character: (UInt8, UInt8, UInt8)] = [
    "K": (0x1a, 0x1c, 0x2c),  // contorno
    "1": (0x73, 0xef, 0xf7),  // fundo claro
    "2": (0x41, 0xa6, 0xf6),  // fundo médio
    "3": (0x3b, 0x5d, 0xc9),  // fundo escuro
    "4": (0x29, 0x36, 0x6f),  // fundo mais escuro
    "Y": (0xff, 0xcd, 0x75),  // pasta
    "H": (0xff, 0xf4, 0xb8),  // brilho da pasta
    "O": (0xef, 0x7d, 0x57),  // sombra da pasta
    "W": (0xf4, 0xf4, 0xf4),  // branco
    "G": (0x94, 0xb0, 0xc2),  // aro da lupa
    "D": (0x56, 0x6c, 0x86),  // cabo da lupa
    "L": (0xa7, 0xf0, 0x70),  // reflexo verde da lente
]
let N = 32
var grid = Array(repeating: Array(repeating: Character("."), count: N), count: N)
func set(_ x: Int, _ y: Int, _ c: Character) { if x >= 0, y >= 0, x < N, y < N { grid[y][x] = c } }
func rect(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: Character) {
    for y in y0...y1 { for x in x0...x1 { set(x, y, c) } }
}

// Fundo ocupando o quadro inteiro (o macOS 26 aplica o formato arredondado sozinho;
// ícone com bordas transparentes ganharia uma moldura cinza).
for y in 0..<N { for x in 0..<N {
    let band: Character = y < 9 ? "2" : y < 25 ? "3" : "4"
    let dither: Character? = (y == 9 || y == 25) && (x + y) % 2 == 0 ? (y == 9 ? "2" : "3") : nil
    set(x, y, dither ?? band)
} }
for x in 6..<26 { set(x, 3, "1") }   // brilho no topo

// Pasta (maior, ocupando o centro)
rect(4, 7, 13, 9, "K"); rect(5, 8, 12, 9, "Y")             // aba
rect(5, 8, 7, 8, "H")
rect(3, 9, 27, 25, "K"); rect(4, 10, 26, 24, "Y")          // corpo
rect(4, 10, 26, 10, "H")                                    // brilho de cima
rect(3, 13, 27, 13, "K")                                    // dobra da frente
rect(4, 14, 26, 14, "H"); rect(4, 15, 5, 21, "H")          // brilho da frente
rect(4, 23, 26, 24, "O"); rect(25, 15, 26, 22, "O")        // sombra

// Lupa menor, no canto de baixo à direita
let lcx = 21.5, lcy = 20.5, lr = 4.3
for y in 0..<N { for x in 0..<N {
    let d = ((Double(x) + 0.5 - lcx) * (Double(x) + 0.5 - lcx) + (Double(y) + 0.5 - lcy) * (Double(y) + 0.5 - lcy)).squareRoot()
    if d <= lr + 0.95 && d > lr { set(x, y, "K") }
    else if d <= lr && d > lr - 1.25 { set(x, y, "W") }
    else if d <= lr - 1.25 { set(x, y, "2") }
} }
set(20, 19, "W"); set(21, 19, "W"); set(20, 20, "W")        // reflexo
set(22, 22, "1")
// cabo (diagonal com contorno)
for i in 0..<3 {
    let x = 25 + i, y = 24 + i
    set(x - 1, y + 1, "K"); set(x + 1, y - 1, "K"); set(x + 1, y + 1, "K"); set(x + 2, y, "K"); set(x, y + 2, "K")
    set(x, y, "D"); set(x + 1, y, "D"); set(x, y + 1, "D")
}
// brilhinho (estrela de 1 pixel) no canto de cima, charme de 8 bits
set(23, 5, "W"); set(22, 6, "1"); set(24, 6, "1"); set(23, 6, "W"); set(23, 7, "1")

// Gera o PNG: cada pixel vira um bloco (sem suavização)
func render(size: Int, artSize: Int) -> Data {
    let scale = artSize / N
    let offset = (size - scale * N) / 2
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: size * 4, bitsPerPixel: 32)!
    let data = rep.bitmapData!
    memset(data, 0, size * size * 4)
    for gy in 0..<N { for gx in 0..<N {
        guard let c = palette[grid[gy][gx]] else { continue }
        for dy in 0..<scale { for dx in 0..<scale {
            let i = ((offset + gy * scale + dy) * size + offset + gx * scale + dx) * 4
            data[i] = c.0; data[i + 1] = c.1; data[i + 2] = c.2; data[i + 3] = 255
        } }
    } }
    return rep.representation(using: .png, properties: [:])!
}
// Ícone de app do macOS: arte em ~81% da tela (832 de 1024)
try! render(size: 1024, artSize: 1024).write(to: URL(fileURLWithPath: "icon_1024.png"))
// Tamanhos pequenos também em blocos inteiros, para não borrar
for (size, art) in [(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512)] {
    try! render(size: size, artSize: art).write(to: URL(fileURLWithPath: "icon_px_\(size).png"))
}
