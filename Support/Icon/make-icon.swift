// Disegna l'icona di Arqpad: cornice nera e schermo viola come nel riferimento,
// con una pagina stilizzata (titolo, attività fatta, tabella) = note, compiti e database.
// Uso: swift make-icon.swift <cartella di uscita>
import AppKit
import CoreGraphics

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// `mac`: forma già arrotondata con margini (griglia delle icone del Mac);
/// altrimenti quadrato pieno, che iPadOS ritaglia da solo.
func drawIcon(size: CGFloat, mac: Bool) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = size / 1024
    ctx.scaleBy(x: s, y: s)

    // Cornice esterna
    let outer: CGRect = mac ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: 1024, height: 1024)
    let outerRadius: CGFloat = mac ? 185 : 0
    if mac {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
        ctx.addPath(CGPath(roundedRect: outer, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil))
        ctx.setFillColor(color(0x0B0B10))
        ctx.fillPath()
        ctx.restoreGState()
    } else {
        ctx.setFillColor(color(0x0B0B10))
        ctx.fill(outer)
    }

    // Schermo viola: indaco in alto, lilla rosato in basso
    let inset = outer.width * (mac ? 0.085 : 0.11)
    let screen = outer.insetBy(dx: inset, dy: inset)
    let screenRadius = mac ? outerRadius - inset * 0.75 : screen.width * 0.2
    let screenPath = CGPath(roundedRect: screen, cornerWidth: screenRadius, cornerHeight: screenRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(screenPath)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: space,
                              colors: [color(0x2A1676), color(0x5B2DBF), color(0x9B5CE6), color(0xE9B4F4)] as CFArray,
                              locations: [0, 0.38, 0.72, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: screen.maxY), end: CGPoint(x: 0, y: screen.minY), options: [])
    // Riflesso morbido in alto, come il vetro
    let gloss = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.16), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gloss, start: CGPoint(x: 0, y: screen.maxY), end: CGPoint(x: 0, y: screen.midY + screen.height * 0.1), options: [])
    ctx.restoreGState()

    // Pagina: titolo, attività fatta, tabella (coordinate dal basso)
    let unit = screen.width / 100
    let left = screen.minX + unit * 20
    let width = unit * 60
    let white = color(0xFFFFFF, 0.96)
    let soft = color(0xFFFFFF, 0.55)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -unit * 0.8), blur: unit * 3, color: color(0x1A0B4A, 0.35))

    func bar(_ x: CGFloat, _ yTop: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGColor) {
        let r = CGRect(x: x, y: screen.maxY - yTop - h, width: w, height: h)
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
        ctx.setFillColor(c)
        ctx.fillPath()
    }

    // Titolo e riga di testo
    bar(left, unit * 20, width * 0.62, unit * 7, white)
    // Attività fatta: casella con spunta + riga
    let box = CGRect(x: left, y: screen.maxY - unit * 35.5 - unit * 7.5, width: unit * 7.5, height: unit * 7.5)
    ctx.addPath(CGPath(roundedRect: box, cornerWidth: unit * 2, cornerHeight: unit * 2, transform: nil))
    ctx.setFillColor(white)
    ctx.fillPath()
    bar(left + unit * 11.5, unit * 36.5, width * 0.62, unit * 5, soft)

    // Tabella (database): contorno, riga di intestazione piena, divisori
    let table = CGRect(x: left, y: screen.maxY - unit * 51 - unit * 29, width: width, height: unit * 29)
    let tableRadius = unit * 4
    let line = unit * 2.4
    ctx.addPath(CGPath(roundedRect: table.insetBy(dx: line / 2, dy: line / 2), cornerWidth: tableRadius, cornerHeight: tableRadius, transform: nil))
    ctx.setStrokeColor(white)
    ctx.setLineWidth(line)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: table, cornerWidth: tableRadius, cornerHeight: tableRadius, transform: nil))
    ctx.clip()
    let header = CGRect(x: table.minX, y: table.maxY - table.height / 3, width: table.width, height: table.height / 3)
    ctx.setFillColor(white)
    ctx.fill(header)
    ctx.setFillColor(white)
    // Divisori: una riga orizzontale e due colonne
    ctx.fill(CGRect(x: table.minX, y: table.minY + table.height / 3 - line / 2, width: table.width, height: line))
    for i in 1...2 {
        let x = table.minX + table.width * CGFloat(i) / 3 - line / 2
        ctx.fill(CGRect(x: x, y: table.minY, width: line, height: table.height))
    }
    ctx.restoreGState()

    // Spunta (scavata nella casella, colore dello schermo)
    ctx.saveGState()
    ctx.setStrokeColor(color(0x5B2DBF))
    ctx.setLineWidth(unit * 1.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: box.minX + box.width * 0.24, y: box.minY + box.height * 0.52))
    ctx.addLine(to: CGPoint(x: box.minX + box.width * 0.43, y: box.minY + box.height * 0.3))
    ctx.addLine(to: CGPoint(x: box.minX + box.width * 0.77, y: box.minY + box.height * 0.72))
    ctx.strokePath()
    ctx.restoreGState()

    return ctx.makeImage()!
}

func save(_ image: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
save(drawIcon(size: 1024, mac: false), "AppIcon-iPad-1024.png")
for size in [16, 32, 64, 128, 256, 512, 1024] {
    save(drawIcon(size: CGFloat(size), mac: true), "AppIcon-Mac-\(size).png")
}
print("ok")
