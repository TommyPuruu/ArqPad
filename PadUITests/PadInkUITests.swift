import XCTest

/// Prova della penna nel simulatore: tocchi veri sulla tela (nel simulatore anche il dito disegna).
/// Durante la pausa finale, con il dito ancora giù, lo script fotografa lo schermo: si vede dove PencilKit
/// mostra il tratto mentre lo si sta disegnando. Gli argomenti dell'app arrivano da ARQ_ARGS ("a|b|c").
final class PadInkUITests: XCTestCase {
    func testLiveStroke() throws {
        let app = XCUIApplication()
        let args = ProcessInfo.processInfo.environment["ARQ_ARGS"] ?? "-apri|Pagina vuota|-penna"
        app.launchArguments = args.split(separator: "|").map(String.init)
        app.launch()
        sleep(5)
        let marker = ProcessInfo.processInfo.environment["ARQ_MARKER"] ?? "/tmp/arq-marker"
        // ARQ_LINEA = "x1,y1,x2,y2" (frazioni dello schermo); di base una riga in mezzo alla pagina.
        let line = (ProcessInfo.processInfo.environment["ARQ_LINEA"] ?? "0.40,0.55,0.75,0.62").split(separator: ",").compactMap { Double($0) }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: line[0], dy: line[1]))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: line[2], dy: line[3]))
        FileManager.default.createFile(atPath: marker, contents: Data("inizio".utf8))
        start.press(forDuration: 0.2, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 4)
        sleep(4)
    }

    /// Il crash di dicembre: si scrive su una pagina, si passa a un'altra e si annulla con due dita.
    func testUndoAfterChangingPage() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Pagina vuota", "-crea-prova", "-nuova-pagina-comandi", "-penna", "-prima-penna", "-annulla-ogni-3s"]
        app.launch()
        sleep(4)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.70))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.70, dy: 0.75)))
        // La pagina cambia larghezza (schermo intero e ritorno): l'inchiostro viene ricollocato.
        app.buttons["Schermo intero"].firstMatch.tap()
        sleep(4)
        app.buttons["Esci da schermo intero"].firstMatch.tap()
        sleep(4)
        app.staticTexts["Tutti i comandi (nuova)"].firstMatch.tap()
        sleep(5)
        // L'elenco crea solo le righe visibili: si scorre fino alla pagina.
        let empty = app.staticTexts["Pagina vuota"].firstMatch
        for _ in 0..<8 where !(empty.exists && empty.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4)))
        }
        empty.tap()
        sleep(5)
        XCTAssertEqual(app.state, .runningForeground, "L'app si è chiusa annullando")
    }

    /// Pizzico sul lato destro della pagina: lo zoom deve restare sotto le dita (lo scarto è nel registro).
    func testPinchOnTheRight() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Tutti i comandi (nuova)", "-schermo-intero", "-registro-penna", log]
        app.launch()
        sleep(3)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        sleep(1)
        let column = app.descendants(matching: .any).matching(NSPredicate(format: "value == 'Colonna 3' OR label == 'Colonna 3'")).firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 5))
        column.pinch(withScale: 1.8, velocity: 1.5)
        sleep(1)
        keep("pizzico")
        column.pinch(withScale: 0.3, velocity: -1.5)
        sleep(1)
        keep("ritorno")
        // In modalità penna le dita toccano la tela: pizzico e scorrimento devono arrivare lo stesso alla pagina.
        app.launchArguments = ["-apri", "Pagina vuota", "-schermo-intero", "-penna", "-prima-penna", "-registro-penna", log]
        app.launch()
        sleep(3)
        let canvas = app.scrollViews.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.height > 500 }.last
        try XCTUnwrap(canvas).pinch(withScale: 1.8, velocity: 1.5)
        sleep(1)
        keep("pizzico-penna")
    }

    /// Penna dopo lo scorrimento della pagina: il tratto resta sotto il tocco anche più in basso.
    func testStrokeAfterScrolling() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        for extra in [[], ["-schermo-intero"], ["-schermo-intero", "-zoom", "2"]] {
            app.launchArguments = ["-apri", "Pagina vuota", "-penna", "-prima-penna", "-scorri-prova", "250", "-registro-penna", log] + extra
            app.launch()
            sleep(4)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
            sleep(2)
            keep("scorri" + extra.joined())
        }
    }

    /// Un tratto breve e subito uno lungo: il salvataggio del primo non deve toccare il secondo, ancora in corso.
    func testSaveDuringStroke() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Pagina vuota", "-penna", "-prima-penna", "-schermo-intero", "-registro-penna", log]
        app.launch()
        sleep(4)
        for i in 0..<4 {
            let y = 0.70 + Double(i) * 0.05
            func at(_ x: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
            at(0.05).press(forDuration: 0.01, thenDragTo: at(0.10), withVelocity: .fast, thenHoldForDuration: 0)
            at(0.15).press(forDuration: 0.01, thenDragTo: at(0.75), withVelocity: 120, thenHoldForDuration: 0.5)
        }
        sleep(2)
    }

    /// Dallo schermo intero (anche ingrandito) si torna alla barra laterale: la pagina deve rientrare tutta a destra.
    func testBackToSidebar() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        defer { XCUIDevice.shared.orientation = .portrait }
        /// Ultima larghezza della finestra della pagina, dal registro.
        func lastWidth() -> String {
            let lines = (try? String(contentsOfFile: log, encoding: .utf8))?.components(separatedBy: "\n") ?? []
            let line = lines.last { $0.contains("FINESTRA (") && !$0.contains("(0.0") } ?? ""
            return String(line.components(separatedBy: "FINESTRA (").last?.prefix { $0 != "," } ?? "")
        }
        for (name, orientation) in [("verticale", UIDeviceOrientation.portrait), ("orizzontale", .landscapeLeft)] {
            XCUIDevice.shared.orientation = orientation
            for (kind, title) in [("testo", "Tutti i comandi (nuova)"), ("inchiostro", "Pagina vuota")] {
                app.launchArguments = ["-apri", title, "-registro-penna", log, "-inchiostro-prova"]
                app.launchArguments += kind == "testo" ? ["-nuova-pagina-comandi"] : ["-crea-prova", "-quadretti"]
                app.launch()
                XCTAssertTrue(app.buttons["Schermo intero"].firstMatch.waitForExistence(timeout: 20))
                sleep(1)
                keep("\(name)-\(kind)-prima")
                let normal = lastWidth()
                let heading = app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", title)).firstMatch
                XCTAssertTrue(heading.waitForExistence(timeout: 5))
                let left = heading.frame.minX
                app.buttons["Schermo intero"].firstMatch.tap()
                sleep(2)
                let page = app.scrollViews.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.height > 500 }.last
                try XCTUnwrap(page).pinch(withScale: 2, velocity: 2)
                sleep(1)
                keep("\(name)-\(kind)-zoom")
                app.buttons["Esci da schermo intero"].firstMatch.tap()
                let back = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in lastWidth() == normal }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 5), .completed, "\(name) \(kind): larga \(lastWidth()) invece di \(normal)")
                // Se il titolo è rimasto sopra lo schermo si torna in cima: conta la posizione in orizzontale.
                for _ in 0..<3 where !heading.exists || heading.frame.minX.isInfinite {
                    app.scrollViews.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.height > 500 }.last?.swipeDown()
                }
                let placed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(heading.frame.minX - left) < 2 }, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [placed], timeout: 5), .completed, "\(name) \(kind): titolo a \(heading.frame.minX) invece di \(left)")
                keep("\(name)-\(kind)-dopo")
            }
        }
    }

    /// Disegna lungo i punti (frazioni dello schermo) e resta fermo alla fine.
    private func draw(_ app: XCUIApplication, _ points: [(Double, Double)], step: Double = 0.016, hold: Double = 0) {
        let size = app.frame.size
        let error = ArqTouchPath(points.map { NSValue(cgPoint: CGPoint(x: $0.0 * size.width, y: $0.1 * size.height)) }, step, hold)
        XCTAssertNil(error)
        Thread.sleep(forTimeInterval: 0.9)
    }

    private func circle(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, over: Double = 0.04) -> [(Double, Double)] {
        (0...60).map { i in
            let a = Double(i) / 60 * 2 * .pi * (1 + over) - .pi / 2
            return (x + cos(a) * rx, y + sin(a) * ry)
        }
    }

    private func wave(_ period: Double) -> [(Double, Double)] {
        (0...40).map { i -> (Double, Double) in
            let t = Double(i)
            return (0.25 + t * 0.011, 0.45 + sin(t / period) * 0.01)
        }
    }

    private func line(_ x1: Double, _ x2: Double, _ y: Double) -> [(Double, Double)] {
        (0...20).map { (x1 + (x2 - x1) * Double($0) / 20, y) }
    }

    /// Il cerchio da solo non seleziona; tenendo premuto sul suo bordo subito dopo, sì; dopo qualche secondo non più.
    func testCircleAndHold() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova penna", "-crea-prova", "-penna", "-prima-penna", "-schermo-intero", "-registro-penna", log]
        app.launch()
        sleep(4)
        func selections() -> Int { (try? String(contentsOfFile: log, encoding: .utf8))?.components(separatedBy: "SELEZIONE").count ?? 1 }
        let border = [(0.475 + 0.14, 0.415), (0.475 + 0.14, 0.4152)]
        draw(app, line(0.40, 0.55, 0.40))
        draw(app, line(0.40, 0.55, 0.43))
        let before = selections()
        // Penna ferma alla fine del cerchio: resta un cerchio.
        draw(app, circle(0.475, 0.415, 0.14, 0.06, over: -0.06), hold: 1.2)
        XCTAssertEqual(selections(), before, "Il cerchio da solo ha selezionato")
        sleep(5)
        draw(app, border, hold: 1.2)
        XCTAssertEqual(selections(), before, "Il bordo di un cerchio vecchio ha selezionato")
        draw(app, circle(0.475, 0.415, 0.14, 0.06, over: -0.06))
        // Al centro, non sul bordo: non succede niente. (Un puntino annulla il cerchio: se ne fa un altro.)
        draw(app, [(0.475, 0.385), (0.475, 0.3852)], hold: 0.8)
        XCTAssertEqual(selections(), before, "Premuto dentro il cerchio, non sul bordo")
        draw(app, circle(0.475, 0.415, 0.14, 0.06, over: -0.06))
        keep("lazo-cerchio")
        draw(app, border, hold: 1.0)
        keep("lazo-premuto")
        XCTAssertEqual(selections(), before + 1, "Premuto sul bordo: niente selezione")
    }

    /// Evidenziatore normale e a punta dritta: vanno sotto la penna; un solo "annulla" li toglie.
    func testHighlighter() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        for kind in ["marker", "markerFlat"] {
            app.launchArguments = ["-apri", "Prova penna", "-crea-prova", "-penna", "-prima-penna", "-schermo-intero", "-registro-penna", log, "-poi-strumento", kind]
            app.launch()
            sleep(4)
            draw(app, line(0.25, 0.70, 0.40))
            draw(app, wave(4))
            sleep(5)
            draw(app, line(0.22, 0.75, 0.40))
            draw(app, wave(6))
            keep("\(kind)-dopo")
            app.launchArguments += ["-annulla-ogni-3s"]
        }
        sleep(1)
    }

    /// Tela infinita: scrivere in un foglietto, spostarlo, ingrandire, annullare, disegnare, riaprire.
    func testBoard() throws {
        guard let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        let base = ["-apri", "Prova tela", "-schermo-intero", "-prima-penna", "-registro-penna", log]
        app.launchArguments = base + ["-crea-prova", "-tela-prova"]
        app.launch()
        func element(_ prefix: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        }
        func center(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
        let note = element("Foglietto,")
        XCTAssertTrue(note.waitForExistence(timeout: 20))
        keep("tela-1-inizio")

        center(note).doubleTap()
        let field = app.descendants(matching: .any)["testo-tela"].firstMatch
        guard field.waitForExistence(timeout: 5) else { keep("tela-errore"); return XCTFail("Il doppio tocco non apre il testo") }
        app.typeText("Ciao tela")
        keep("tela-2-testo")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        // Il foglietto di prova ha già un testo: quello nuovo si aggiunge in fondo.
        let written = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Foglietto' AND label CONTAINS 'Ciao tela'")).firstMatch
        XCTAssertTrue(written.waitForExistence(timeout: 5), "Testo non salvato")

        let before = written.frame
        // Si sceglie e si sposta tenendo premuto: un trascinamento veloce muove la tela.
        center(written).press(forDuration: 0.6, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.72)))
        let moved = written.frame
        XCTAssertGreaterThan(moved.midY - before.midY, 80, "Il foglietto non si sposta con il dito")
        XCTAssertTrue(app.buttons["Duplica"].firstMatch.waitForExistence(timeout: 3), "Manca la barra dell'elemento")
        keep("tela-3-spostato")

        app.buttons["Annulla"].firstMatch.tap()
        let back = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(written.frame.midY - before.midY) < 3 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 5), .completed, "Annulla non riporta il foglietto al suo posto")
        app.buttons["Ripristina"].firstMatch.tap()

        // Il dito sul vuoto sposta la tela.
        let here = written.frame
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.82)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.7)))
        let scrolled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(written.frame.midY - here.midY) > 40 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [scrolled], timeout: 5), .completed, "Il dito non sposta la tela")

        let small = written.frame.width
        app.pinch(withScale: 2, velocity: 2)
        let bigger = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in written.frame.width > small * 1.4 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [bigger], timeout: 5), .completed, "Il pizzico non ingrandisce")
        keep("tela-4-zoom")

        // Penna: nel simulatore disegna il dito quando la modalità penna è accesa.
        app.buttons["Scrivi a mano sulla tela"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Smetti di scrivere a mano"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        draw(app, [(0.35, 0.55), (0.4, 0.5), (0.45, 0.55), (0.5, 0.6), (0.55, 0.55)])
        keep("tela-5-penna")
        sleep(1)
        XCUIDevice.shared.press(.home)
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(written.waitForExistence(timeout: 20), "Riaprendo la tela il foglietto non c'è")
        keep("tela-6-riaperta")
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
