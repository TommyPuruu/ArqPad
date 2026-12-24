import CoreGraphics
import Foundation

// Riconosce un simbolo matematico scritto a mano confrontando la nuvola dei suoi punti con quella dei modelli:
// non conta in che ordine o verso sono stati fatti i tratti. I modelli sono disegnati qui sotto; quelli
// aggiunti correggendo una lettura sbagliata (InkMemory) insegnano la propria calligrafia.

nonisolated struct InkCloud: Sendable, Codable, Equatable {
    static let size = 36
    /// Punti centrati, con il lato più lungo uguale a 1.
    var x: [Float], y: [Float]
    /// Direzione del tratto in ogni punto, senza verso (coseno e seno dell'angolo doppio).
    var dx: [Float], dy: [Float]
    /// Larghezza / (larghezza + altezza): 1 = orizzontale, 0 = verticale.
    var aspect: Float
    var strokes: Int
    /// Distanza tra inizio e fine del tratto (solo se è uno): distingue la c dallo 0.
    var gap: Float

    init?(_ input: [[CGPoint]]) {
        let lines = input.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        let all = lines.joined()
        let minX = all.map(\.x).min()!, maxX = all.map(\.x).max()!, minY = all.map(\.y).min()!, maxY = all.map(\.y).max()!
        let side = max(maxX - minX, maxY - minY, 0.0001)
        // Chi scrive stretto o largo: le proporzioni contano, ma solo in parte.
        let wide = max((maxX - minX) / side, 0.12), tall = max((maxY - minY) / side, 0.12)
        let sx = side * Foundation.pow(wide, 0.6), sy = side * Foundation.pow(tall, 0.6)
        let total = lines.reduce(0.0) { $0 + zip($1, $1.dropFirst()).reduce(0.0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
        let n = Self.size, step = max(total / Double(n), 0.0001)
        var px: [Float] = [], py: [Float] = [], ax: [Float] = [], ay: [Float] = []
        var carry = step / 2
        for line in lines {
            for (a, b) in zip(line, line.dropFirst()) {
                let length = hypot(b.x - a.x, b.y - a.y)
                guard length > 0 else { continue }
                let angle = 2 * atan2(b.y - a.y, b.x - a.x)
                while carry <= length, px.count < n {
                    let t = carry / length
                    px.append(Float((a.x + (b.x - a.x) * t - (minX + maxX) / 2) / sx))
                    py.append(Float((a.y + (b.y - a.y) * t - (minY + maxY) / 2) / sy))
                    ax.append(Float(cos(angle))); ay.append(Float(sin(angle)))
                    carry += step
                }
                carry -= length
            }
        }
        while px.count < n { px.append(px.last ?? 0); py.append(py.last ?? 0); ax.append(ax.last ?? 1); ay.append(ay.last ?? 0) }
        x = px; y = py; dx = ax; dy = ay
        aspect = Float((maxX - minX) / max(maxX - minX + maxY - minY, 0.0001))
        strokes = lines.count
        gap = lines.count == 1 ? Float(hypot(lines[0][0].x - lines[0].last!.x, lines[0][0].y - lines[0].last!.y) / side) : -1
    }

    /// 0 = uguali. `limit`: oltre questo valore si smette di calcolare.
    func distance(to o: InkCloud, limit: Float) -> Float {
        let extra = Self.aspectWeight * abs(aspect - o.aspect) + 0.014 * Float(min(3, abs(strokes - o.strokes)))
            + (gap >= 0 && o.gap >= 0 ? 0.1 * abs(gap - o.gap) : 0)
        guard extra < limit else { return extra }
        return max(half(o, limit - extra), o.half(self, limit - extra)) + extra
    }

    /// Distanza (quadratica, così un pezzo mancante pesa) di ogni punto dal più vicino dell'altra nuvola, contando anche la direzione.
    /// Quattro punti alla volta: è il conto che si fa più spesso.
    private func half(_ o: InkCloud, _ limit: Float) -> Float {
        let n = Self.size, stop = limit * limit * Float(n)
        return x.withUnsafeBytes { ax in y.withUnsafeBytes { ay in dx.withUnsafeBytes { au in dy.withUnsafeBytes { av in
            o.x.withUnsafeBytes { bx in o.y.withUnsafeBytes { by in o.dx.withUnsafeBytes { bu in o.dy.withUnsafeBytes { bv in
                var total: Float = 0
                let wide = MemoryLayout<SIMD4<Float>>.size, turn = SIMD4<Float>(repeating: Self.turnWeight)
                for i in 0..<n {
                    let at = i * 4
                    let px = SIMD4<Float>(repeating: ax.loadUnaligned(fromByteOffset: at, as: Float.self)), py = SIMD4<Float>(repeating: ay.loadUnaligned(fromByteOffset: at, as: Float.self))
                    let pu = SIMD4<Float>(repeating: au.loadUnaligned(fromByteOffset: at, as: Float.self)), pv = SIMD4<Float>(repeating: av.loadUnaligned(fromByteOffset: at, as: Float.self))
                    var best = SIMD4<Float>(repeating: .greatestFiniteMagnitude)
                    var j = 0
                    while j < n * 4 {
                        let a = px - bx.loadUnaligned(fromByteOffset: j, as: SIMD4<Float>.self), b = py - by.loadUnaligned(fromByteOffset: j, as: SIMD4<Float>.self)
                        let c = pu * bu.loadUnaligned(fromByteOffset: j, as: SIMD4<Float>.self) + pv * bv.loadUnaligned(fromByteOffset: j, as: SIMD4<Float>.self)
                        let d = a * a + b * b + turn - turn * c
                        best.replace(with: d, where: d .< best)
                        j += wide
                    }
                    let two = best.lowHalf.replacing(with: best.highHalf, where: best.highHalf .< best.lowHalf)
                    total += Swift.min(two.x, two.y)
                    if total > stop { break }
                }
                return (total / Float(n)).squareRoot()
            } } } }
        } } } }
    }

    private static let turnWeight: Float = 0.035
    private static let aspectWeight: Float = 0.08
}

nonisolated enum InkSymbols {
    struct Template: Sendable { var label: String; var cloud: InkCloud; var own: Bool }

    /// Coordinate in base 36 su una griglia: y = 0 in cima alle lettere alte, a = in cima alla x, p = la riga, z = in fondo alla g.
    /// Un punto ripetuto è uno spigolo; "|" separa i tratti.
    static let drawings: [String: [String]] = [
        "0": ["80 20 05 0k 2p 8p ek e5 80", "80 30 05 0c 0k 4p 9p fk fc f5 c0 80", "70 20 07 0i 3p 8p bi b7 80 70", "80 30 0c 3p 9p fc c0 80 60", "c3 71 08 0i 5p bn fg e7 a1 60"],
        "1": ["07 70 70 7p", "60 60 6p", "0a 90 90 9p", "0a 90 90 9p 9p|2p gp", "06 60 60 6p", "80 80 3p", "0b 70 70 7p|0p ep", "70 7p|1p dp", "0c 80 80 7p"],
        "2": ["26 50 a0 c5 9d 0o 0o 5m bp go", "05 30 a0 e6 ad 0p 0p fp", "04 50 c1 d8 7h 0p 0p gp", "05 40 b0 e6 8g 1p 0m 4l fp", "08 13 60 b1 c7 9d 0o 0o 5m cp ho", "07 22 80 d3 d8 7g 0p 0p 7o gp", "25 70 c3 a9 0p 0p 5n 9o ep"],
        "3": ["14 50 c1 d7 6b 6b dd fj ao 4p 0l", "00 e0 e0 6a 6a eg ek 9p 0n", "03 60 c3 b8 5b 5b ce ek 9p 3p 0m", "01 71 c5 99 4c 4c bf dk 8p 0o", "00 c0 c0 5b 5b ch bn 4p 0n"],
        "4": ["90 90 0h 0h fh|aa ap", "10 1c 1c ec|c0 cp", "a0 0i 0i fi|a0 ap", "20 0d 0d ed|b2 9p", "0a 0a 0i 0i di|d0 dp", "10 0e 0e de|a0 ap", "40 1c 0g 0g dg|b5 9p", "70 0j 0j gj|b9 bp", "bp b0 b0 0h 0h gh", "54 16 0c 4h af f9 j0 i6 ge gp", "10 1c 3i 8i df f0 f0 fp", "30 1a 2h bg e0 e0 dp"],
        "5": ["e0 20 20 1a 1a a9 fh do 5p 0m", "20 1a 1a a9 fh do 5p 0m|20 f0", "g0 40 40 2b 2b 99 dg an 4p 0n", "20 1b 1b 9b eh bo 4p 0n|20 h1", "30 2b 2b ac eh co 5p 0m|30 e0", "d0 30 30 3a cd cm 6p 0n"],
        "6": ["c0 43 0d 0l 5p cn eh 9c 3d 0i", "90 28 0i 3p ap di 9d 2g 0j", "a0 38 0j 5p bm ch 6e 1i", "a0 47 0f 2n 7p cl bg 6d 1h", "80 19 0j 4p bo dj ae 4d 0j"],
        "7": ["04 00 00 f0 f0 5p|2c cc", "00 e0 e0 5p", "00 e0 e0 5p|2c cc", "03 00 00 f0 f0 8d 6p", "00 f0 f0 5p|3e ee", "01 d0 d0 8c 5p|3d dd", "02 70 f0 f0 9b 6p"],
        "8": ["e4 80 14 3a cf fk 9p 1m 1h 8c e6 d2 80", "70 13 3a 7c dg cn 6p 0m 1g 7c d8 d3 70", "70 15 7b d5 70|7b 0i 7p ei 7b", "c3 60 13 4a bh bn 6p 0m 3g ab d5 a0 60", "60 14 6b c5 60|6b 0j 6p dj 6b"],
        "9": ["e5 80 14 1a 6d cb e5 e5 ci 8p", "e4 80 14 1a 6d cb e4 e4 dp", "d5 80 05 3c ab d4 d4 dj 9p 2o", "d2 80 13 0a 4d ac d2 d2 bp", "c3 61 06 3c 9b d4 d4 cf ap", "d6 71 16 5d d6 d6 bp"],
        "x": ["0c 3a 6d 8m bp fn|fb ca 8f 6l 3p 0n", "1a cp|fa 0p", "0a ep|ea 0p", "0a 3b 7h bo eo|ea 7h 0p", "0b 4a 7e 7l 3p 0n|ec aa 7e 7l bp eo", "0a dp|fa 0p", "0a cp|ca 0p", "1a 4b 7g ap do|fb 8g 2o 0p", "0b 5a 6h 3p 0o|eb 9a 7h ap eo"],
        "y": ["0a 7o|ea 2z", "0a 1k 7o dk ea ea dq 8z 1w", "0a 7m|ea 7m 0z", "0b 2a 3i 8n dh ea ea bv 5z 0v", "0a 5m ea ea 2z", "0a 6k|da 0z", "0a 1h 5l bj ea|ea dr 9z 3z", "0a 7l|fa 7l 2z", "1a 0h 4m ak da da cr 6z 0x"],
        "a": ["1c 5a ac bg bp bp fp|bf 4g 0k 2o 6p bk", "8a 1e 0k 4p ak eb ea co gp", "eb 8a 1e 0k 4p ao eh ea ea ej gp", "db 6a 0g 1n 6p ck db db do ip", "ea 7a 0h 3p 9o ea ea ep", "ba 4a 0h 3p 8o ba ba cp", "ca 6a 0j 5p cj ca|ca cp ep"],
        "b": ["00 0p|0g 6a ce dl 8p 0m", "00 00 0p 0p 0g 6a ce dl 8p 0o", "30 0m 5p cl ae 3f", "00 0p|0f 7b ci 8p 0p", "10 0m 4p bk 8e 1h"],
        "c": ["dc 8a 1d 0j 4p dm", "bb 5a 0h 5p dn", "da 3c 0i 4p do", "eb 7a 0i 7p ep"],
        "d": ["eg 8a 1d 0j 4p bn ee e0 e0 ep", "da 5b 0h 3p ao e0 e0 ep ho", "c0 cp|cd 5a 0i 5p cl", "cc 6a 0i 4p cj c0 c0 cp", "db 5a 0j 6p dh d0 d0 dn gp"],
        "e": ["1h dg db 8a 2c 0i 3o 8p eo", "0i 9g cc 8a 3c 1i 5p co", "0j ae a9 6a 2g 4o 9p eo", "0h bh ba 5a 0h 4p cn", "2i ae 9a 4a 0i 5p dm"],
        "f": ["h2 e0 a5 7k 4w 1z|3b eb", "e1 a0 74 6p|1a ca", "f2 b0 85 7k 5u 0z|2b db", "d2 90 65 5p|0c bc", "f3 c0 85 6p 3z 0x|1d ed", "c1 70 45 4p|0a aa", "d2 81 57 5p|0d bd", "e3 a0 66 6q 2z|1c cc", "2e 1h 6g ad d9 e4 b1 70 61 7b 9j bq cw az 5x 2u 0p 1m 4l 8j cj", "6g ad d7 c1 80 62 7a 9k bs az 6z 2u 2p 5l 9j ci", "0h 5g b8 c2 90 64 6g 6t 5z 2w 3q 8i ch"],
        "g": ["ec 8a 1c 0i 4o ak eb eb er 9z 1w", "da 5a 0h 5o dc dc cu 6z 0v", "ca 4a 0i 5o ci ca ca bt 5z 0x", "db 6a 1e 4l dd db db dv 7z 1y"],
        "h": ["00 0p 0p 0g 7a cd dp", "20 1p 1p 4d 9b cf bp gn", "00 0p|0h 5a bc bp", "10 0p 0p 2e 8a ce cp"],
        "i": ["3a 3p|33 34", "0c 3a 3p 7o|43 44", "0a 0p|03 04", "2b 1m 5p 8n|33 43"],
        "k": ["00 0p|ca 0i 0i dp", "00 0p|ba 0g 0g 4h cp", "00 0p|c9 0h 0h cp", "20 0p|d9 1i 6h dp"],
        "l": ["0i 88 73 40 28 3k 8p cn", "20 0k 3p 8o", "00 0k 2p 6o", "0j 75 60 35 2k 6p an"],
        "m": ["0p 3a 1p 8b 9c 7p eb ge ep jo", "0a 0p 0f 4a 8d 8p 8f ca gd gp", "0a 0p 0p 1d 5a 8d 8p 8p 9d da gd gp", "0c 2a 2p 2p 5b 9c 9p 9p cb gc gp jo", "0a 0p 0p 4b 7c 7p 7p ca ed ep", "0p 1a 6d 7p 7p 8c ca dd dp fp"],
        "n": ["0p 3a 3a 1p 8b ca bp ho", "0c 3a 2p 9b dc cn gp", "0a 0p 0p 1e 7a cd dp", "0c 3a 3p 3p 5c aa cd cp gn", "0p 0a 0a 9b cf cp", "0a 0p 0p 3b 9a bd bp", "0b 1a 2p 2p 6b ba cf cp"],
        "o": ["8a 1d 0j 5p co ei cb 8a", "7a 0h 6p dh 7a", "9b 4a 0i 6p ch 8a"],
        "p": ["0a 0z|0f 6a ce dk 7p 0m", "0a 0z 0z 0e 7a dd dk 7p 0n", "0b 0z|0c 7a di 7p 0n", "1a 0z 0z 2d 9a dg 9p 1n"],
        "q": ["da 6a 0h 5p cj da da dz dz iw", "dd 7a 1d 0j 5p cm dc dc dz", "da 5a 0h 5o db db dz iv", "ca 5a 0h 4p bk ca ca cz", "da 5a 0i 5p dk da|da dz", "cb 5a 0i 6p cj cb cb cz gv"],
        "r": ["0b 3a 2p 5c 9a cb", "0a 0p 0e 3a 7a", "0a 0p 0p 1f 6a ba", "0b 2a 2p 2p 4d 9a cc", "0a 1p 1p 3d 7a bb", "0b 1a 2p|2f 6a ab"],
        "s": ["db 6a 1c 3g bi dl 8p 0n", "b9 5a 3e 9i 9n 4p 0n", "0p 8a 8a cj 9p 2o", "bc 7a 2b 2f ai bn 6p 0o", "ca 4a 1d 9i 8o 0p", "da 5b 5f bk 8p 1o"],
        "t": ["80 5l 8p co|0b db", "60 6l 9p eo|0a ca", "60 6p|0a ca", "50 4m 8p dm|0c cb", "60 5k 9p cn|0a ba", "50 5p|0b ab", "70 6p|0c ec"],
        "u": ["0a 0j 3p 9p ck ca ca cp", "0a 0m 5p bm da|da dp", "0a 0k 4p am da da dp", "0a 1n 6p bk ca ca dp ho", "0a 1m 6p bl ba|ba cp ep"],
        "v": ["0a 6p ea", "0b 4a 7p ab ea", "0a 6p 6p ca", "0a 5p 5p 9c da", "0a 7p 7p da", "0a 5p 5p bc ea"],
        "w": ["0a 5p 9c dp ia", "0a 0l 4p 8m 9d 9m dp hl ha", "0a 4p 4p 9d 9d ep ep ja", "0a 1m 6p 9k 9a 9k dp ik ja", "0a 3p 3p 8c 8c dp dp ha", "1a 0j 4p 9k 9c 9k dp hi ga"],
        "z": ["0a da da 0p 0p dp", "0a ca ca 1p 1p ep|2h bh", "0b ca ca 0p 0p do", "0a ba ba 0p 0p cp|2i ai"],
        "F": ["00 0p|00 d0|0b ab", "d0 00 00 0p|0b ab"],
        "\\theta": ["80 23 0c 1l 6p bm gd f4 80|1c fc", "70 14 0d 1l 7p dl ed d4 70|0d ed", "80 24 0e 4p 9p dd c3 80|1d dc", "70 1a 2k 7p dh c7 70|2d cd", "60 09 0h 5p bi b8 60|0d bd", "90 2a 1j 6p di d7 90|3e ce", "80 14 0g 6p ei d5 80 80 1d 1d ed"],
        "\\pi": ["0a ia|4a 3p|da dp", "0c 4a ia|5a 4k 1p|da dm hp", "0a ia|4a 4p|ea eo ip", "0b ha|4b 3p|cb bp", "0a ga|3a 3p|ca cm fp"],
        "\\alpha": ["fa bh 7o 3p 0j 3a 7b bk fp", "ha dg 8o 4p 0i 4a 8b dl gp", "ga 9l 4p 0j 4a 9d gp", "fa am 5p 0h 5a ad go"],
        "\\beta": ["0z 28 60 b4 8a 5b 5b cg 9p 2m", "0z 05 50 a3 99 4b 4b bf ak 7p 1n"],
        "\\lambda": ["00 40 fp|7b 0p", "00 30 7e fp|7d 0p", "10 5a ep|7e 0p", "20 60 9h fp|8e 0p"],
        "+": ["0h gh|89 8p", "0h eh|79 7p 7p", "0h gh|80 8p", "0h ch|6b 6n", "0g gh|7a 8o"],
        "-": ["0a ga", "0a gb", "0b ga"],
        "=": ["0a ga|0h gh", "0a ga|0f gf", "0b ga|0i gh", "0b ea|1i ei"],
        "(": ["70 1a 1f 7p", "50 08 0h 5p", "90 19 1g 9p", "60 08 0h 6p", "40 0c 4p", "a0 2a 1j 8p"],
        ")": ["00 6a 6f 0p", "00 58 5h 0p", "00 89 8g 0p", "00 68 6h 0p", "00 4c 0p", "20 8a 7j 0p"],
        "[": ["70 00 00 0p 0p 7p", "60 00 00 0p 0p 6p"],
        "]": ["00 70 70 7p 7p 0p", "00 60 60 6p 6p 0p"],
        "/": ["d0 0p", "a0 0p", "80 0p", "e0 0p"],
        "\\sqrt": ["0h 4e 4e 9p 9p i0", "0g 3f 3f 7p 7p f0 f0 r0", "0f 3c 3c 8p 8p f0 f0 z0", "3c 8p 8p f0 f0 z0", "0h 3e 3e 6p 6p a0 a0 p0", "0c 4p 4p a0 a0 z0 z0 z4", "0f 3c 3c 8p 8p c0 c0 i0"],
        "\\int": ["c2 90 60 6z 3z 0x", "h0 d0 a4 8h 6w 3z 0z", "g2 c0 95 8h 7t 3z 0x", "e3 b0 75 6u 3z 0w", "c2 90 65 6u 4z 0y", "k4 g0 b6 9r 5z 0v", "a2 70 55 5u 2z 0x", "f1 b0 88 7i 5u 2z 0y", "c1 80 64 6v 4z 1y"],
        "\\sum": ["f3 f0 f0 00 00 8c 8c 0p 0p gp gm", "g0 00 00 9c 9c 0p 0p gp", "f0 00 00 7d 7d 0p 0p fp", "e0 00 00 8d 8d 0p 0p ep"],
        "\\infty": ["9h 5c 1d 0h 1l 5m 9h dc id ih il dm 9h", "8g 4c 0g 4k 8g cc gg ck 8g", "dh 7c 1c 0h 3m 8l dh id od qh ol il dh", "7h 3d 0h 3l 7h bd fh bl 7h"],
        "\\to": ["0h kh|fc kh kh fm", "0h kh kh fc|kh fm", "0h kh|gd kh gl", "0h gh|cd gh gh cl"],
        "<": ["e0 0c 0c ep", "c5 0d 0d cl", "d4 0c 0c dk", "ca 0h 0h cp"],
        ">": ["00 ec ec 0p", "05 cd cd 0l", "04 dc dc 0k", "0a ch ch 0p"],
        "\\le": ["e0 0a 0a ek|0p ep", "d0 0a dj|0i dp", "ca 0f 0f ck|0p dp"],
        "\\ge": ["00 ea ea 0k|0p ep", "00 da 0j|0p di", "0a cf cf 0k|0p dp"],
    ]

    static let builtin: [Template] = drawings.flatMap { label, list in
        list.compactMap { text in InkCloud(strokes(text)).map { Template(label: label, cloud: $0, own: false) } }
    }

    /// Quanti tratti ha al massimo ogni simbolo nei modelli.
    static let most: [String: Int] = drawings.mapValues { $0.map { $0.split(separator: "|").count }.max() ?? 1 }

    static var labels: [String] { drawings.keys.sorted() }

    static func strokes(_ text: String) -> [[CGPoint]] {
        text.split(separator: "|").map { line in
            var points: [CGPoint] = [], corners: Set<Int> = []
            for pair in line.split(separator: " ") {
                let c = Array(pair)
                let p = CGPoint(x: Double(Int(String(c[0]), radix: 36) ?? 0), y: Double(Int(String(c[1]), radix: 36) ?? 0))
                if points.last == p { corners.insert(points.count - 1) } else { points.append(p) }
            }
            return smooth(points, corners)
        }
    }

    /// Curva morbida che passa per i punti (Catmull-Rom), spezzata negli spigoli.
    private static func smooth(_ p: [CGPoint], _ corners: Set<Int>) -> [CGPoint] {
        guard p.count > 2 else { return p }
        var out = [p[0]]
        for i in 0..<(p.count - 1) {
            let a = i == 0 || corners.contains(i) ? p[i] : p[i - 1], b = p[i], c = p[i + 1]
            let d = i + 2 >= p.count || corners.contains(i + 1) ? c : p[i + 2]
            for k in 1...8 {
                let t = Double(k) / 8, t2 = t * t, t3 = t2 * t
                func mix(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
                    0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (3 * b - a - 3 * c + d) * t3)
                }
                out.append(CGPoint(x: mix(a.x, b.x, c.x, d.x), y: mix(a.y, b.y, c.y, d.y)))
            }
        }
        return out
    }

    private static let slantCost: Float = 0.03

    struct Guess: Sendable, Equatable { var label: String; var cost: Float }

    /// I simboli più probabili, dal migliore.
    static func guess(_ strokes: [[CGPoint]], own: [Template] = [], count: Int = 5) -> [Guess] {
        // Chi scrive molto inclinato: si prova anche a raddrizzare.
        let clouds = [0, 0.35, 0.8].compactMap { slant -> (InkCloud, Float)? in
            InkCloud(slant == 0 ? strokes : strokes.map { $0.map { CGPoint(x: $0.x + slant * $0.y, y: $0.y) } }).map { ($0, Float(slant) * slantCost) }
        }
        var best: [String: Float] = [:]
        // Chi è molto più lontano del migliore non serve a nessuno: si smette prima di calcolarlo.
        var top: Float = 0.3
        for (cloud, tilt) in clouds { for template in builtin + own {
            // Un modello imparato vale più di uno generico.
            let bonus: Float = template.own ? 0.02 : 0
            let limit = min(top + 0.2, (best[template.label] ?? 0.5) + bonus) - tilt
            let d = max(0, cloud.distance(to: template.cloud, limit: limit) + tilt - bonus)
            if d < best[template.label] ?? 0.5 { best[template.label] = d; top = min(top, d) }
        } }
        return best.map { Guess(label: $0.key, cost: $0.value) }.sorted { ($0.cost, $0.label) < ($1.cost, $1.label) }.prefix(count).map { $0 }
    }
}
