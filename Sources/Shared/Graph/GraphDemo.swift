#if DEBUG
import PencilKit

/// Grafici inventati per le prove e le schermate.
enum GraphDemo {
    static let markdown = """
    $$
    mat(1, 2; 3, 4) vec(x, y) = sum_(k=0)^n binom(n, k) + integral_0^oo e^(-x^2) dif x
    $$

    Studio di funzione

    ```grafico
    f(x) = x^3 - 3x
    f'(x)
    ```

    Area sotto la curva

    ```grafico
    integral_0^2 x^2 dif x
    ```

    ```grafico
    y = a sin(b x)
    a = 2
    b = 1.5
    x^2 + y^2 <= 9
    ```
    """

    /// f(x) = 3⁴√x + 5x³/(2x+ln3) + x¹⁰ scritta da una mano vera, con la f a riccioli e il 4 aperto: si usa con "-formula-mano foto".
    private static let photo = "12,42 10,48 14,50 22,47 30,40 38,30 41,22 40,18 32,13 25,10 22,13 22,22 24,36 29,54 33,70 35,84 33,89 26,90 19,87 12,78 8,68 10,61 16,57 26,54 36,54|67,28 59,32 53,40 52,50 55,59|69,42 66,46 68,50 74,54 83,54|82,41 74,48 68,52 62,54|88,33 91,32 96,38 99,48 96,57 90,63 82,68|112,47 123,46|112,56 125,58|147,32 154,32 160,37 158,43 152,48 159,49 161,54 157,62 150,66 144,65 143,60|173,16 169,18 168,24 171,28 177,26 182,21 187,12 185,18 183,26 183,36|181,41 181,45 182,50 187,60 193,67 198,67 199,58 198,46 195,32 194,26 197,22 208,21 218,21 230,24 240,25|211,46 209,50 213,54 222,60 232,65|228,44 220,53 211,64|260,48 257,62|252,54 262,56 271,56|314,37 304,38 294,36 292,42 292,50 295,55 299,50 305,46 313,46 318,53 315,62 307,69 298,71 290,68|331,48 329,52 336,56 344,60 351,62|351,43 342,54 329,66|357,20 362,18 369,19 373,23 372,27 368,28 368,25 373,27 374,33 369,39 363,42 360,40|287,85 288,82 310,84 340,84 370,83 398,83 407,83 410,81|292,118 292,112 297,106 304,105 308,109 305,119 298,129 290,134 286,134 287,131 292,130 300,132 309,132|317,111 316,115 322,121 330,127 338,130|334,110 326,122 318,132|348,109 350,116 349,125|341,118 355,118|361,98 360,112 359,128|369,128 370,116 374,109 380,110 382,118 382,124 379,128|394,110 400,109 406,112 403,116 397,118 405,118 407,122 403,126 396,126 391,124 391,121|439,65 437,87|426,78 452,78|465,57 467,62 478,71 490,80|486,52 478,66 466,83|494,18 492,45|512,27 513,20 508,19 500,26 496,36 498,44 503,47 512,41 520,28 522,20 517,17 511,18"

    private static func photo(at origin: CGPoint) -> PKDrawing {
        PKDrawing(strokes: photo.split(separator: "|").enumerated().map { n, line in
            let points = line.split(separator: " ").map { pair in
                let v = pair.split(separator: ",").compactMap { Double($0) }
                return PKStrokePoint(location: CGPoint(x: origin.x + v[0], y: origin.y + v[1]), timeOffset: 0, size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.monoline, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceNow: Double(n))))
        })
    }

    /// "-formula-mano <simboli>": una riga scritta a mano, un simbolo dopo l'altro; "^" alza e rimpicciolisce il simbolo dopo.
    static func handwriting(at origin: CGPoint) -> PKDrawing? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-formula-mano"), i + 1 < args.count else { return nil }
        if args[i + 1] == "foto" { return photo(at: origin) }
        var x = origin.x, raised = false, strokes: [PKStroke] = []
        for c in args[i + 1] {
            if c == "^" { raised = true; continue }
            if c == " " { x += 22; continue }
            guard let drawn = InkSymbols.drawings[c == "=" ? "-" : String(c)]?.first else { continue }
            let k = raised ? 1.1 : 1.8, y = origin.y - (raised ? 16 : 0)
            var lines = InkSymbols.strokes(drawn)
            // Il trattino due volte, uno sopra l'altro.
            if c == "=" { lines = [lines[0], lines[0].map { CGPoint(x: $0.x, y: $0.y + 7) }] }
            let left = lines.joined().map(\.x).min() ?? 0
            for line in lines {
                let points = line.map { PKStrokePoint(location: CGPoint(x: x + ($0.x - left) * k, y: y + $0.y * k), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }
                strokes.append(PKStroke(ink: PKInk(.monoline, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSinceNow: Double(strokes.count)))))
            }
            x += ((lines.joined().map(\.x).max() ?? 0) - left) * k + 9
            raised = false
        }
        return PKDrawing(strokes: strokes)
    }
}
#endif
