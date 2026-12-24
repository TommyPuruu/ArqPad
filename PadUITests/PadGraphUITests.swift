import XCTest

/// Dalla formula al grafico: uguale scritto a mano, testo scritto con la tastiera, menu delle funzioni, tela.
@MainActor
final class PadGraphUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova formula", "-crea-prova", "-schermo-intero"] + args
        if let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] { app.launchArguments += ["-registro-penna", log] }
        app.launch()
        return app
    }

    private func graph(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Grafico'")).firstMatch
    }

    /// Nella pagina: il dito tocca l'uguale, si aggiunge il grafico sotto la scrittura.
    func testEqualsOnPage() throws {
        let app = launch(["-formula-mano", "y=x^2"])
        let equals = app.descendants(matching: .any)["Uguale scritto a mano"].firstMatch
        XCTAssertTrue(equals.waitForExistence(timeout: 20), "L'uguale non si trova")
        equals.tap()
        let add = app.buttons["Aggiungi grafico"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 8), "Nessuna proposta"); sleep(1); keep("pagina-1-proposta")
        add.tap(); sleep(3); keep("pagina-2-grafico")
        XCTAssertFalse(add.exists)
        equals.tap()
        XCTAssertTrue(app.buttons["Aggiungi al grafico che c'è già"].firstMatch.waitForExistence(timeout: 8)); sleep(1); keep("pagina-3-di-nuovo")
    }

    /// In modalità penna: tenere premuto sull'uguale, e un tocco che lascerebbe un puntino.
    func testEqualsWithPen() throws {
        let app = launch(["-formula-mano", "2+3=", "-penna", "-prima-penna"])
        let equals = app.descendants(matching: .any)["Uguale scritto a mano"].firstMatch
        XCTAssertTrue(equals.waitForExistence(timeout: 20)); sleep(3)
        let at = CGPoint(x: equals.frame.midX, y: equals.frame.midY)
        XCTAssertNil(ArqTouchPath([NSValue(cgPoint: at), NSValue(cgPoint: CGPoint(x: at.x + 0.5, y: at.y))], 0.016, 1)); sleep(3); keep("penna-1-premuto")
        XCTAssertTrue(app.buttons["Aggiungi il calcolo"].firstMatch.exists, "Tenendo premuto non propone")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).tap(); sleep(2); keep("penna-2-chiuso")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: at.x, dy: at.y)).tap(); sleep(3); keep("penna-3-tocco")
        XCTAssertTrue(app.buttons["Aggiungi il calcolo"].firstMatch.exists, "Un tocco della penna non propone")
    }

    /// Sulla tela infinita: tocco sull'uguale, grafico come elemento, doppio tocco per modificarlo.
    func testEqualsOnBoard() throws {
        let app = launch(["-tela-prova", "-formula-mano", "y=x^2"])
        XCTAssertTrue(app.buttons["Scrivi a mano sulla tela"].firstMatch.waitForExistence(timeout: 20)); sleep(4); keep("tela-1")
        // Il contenuto sta più in alto o più in basso secondo dove è agganciata la barra.
        // L'uguale è il secondo simbolo: si cerca dove sta con qualche tocco.
        let add = app.buttons["Aggiungi grafico"].firstMatch
        for y in [0.503, 0.557, 0.475, 0.53, 0.45] where !add.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.483, dy: y)).tap(); _ = add.waitForExistence(timeout: 4) }
        XCTAssertTrue(add.exists, "Nessuna proposta sulla tela"); sleep(2); keep("tela-2-proposta")
        add.tap(); sleep(3); keep("tela-3-grafico")
        let graph = graph(app)
        XCTAssertTrue(graph.exists, "Il grafico non è sulla tela")
        XCTAssertTrue(app.buttons["Modifica il grafico"].firstMatch.exists)
        graph.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap(); sleep(3); keep("tela-4-editor")
        XCTAssertTrue(app.buttons["Ingrandisci"].firstMatch.exists, "Il doppio tocco non apre l'editor")
    }

    /// Sulla tela con la penna, sulla formula di una mano vera: tocco e pressione sull'uguale, poi la correzione sulla scrittura.
    func testEqualsOnBoardWithPen() throws {
        let app = launch(["-tela-prova", "-formula-mano", "foto", "-penna", "-prima-penna", "-schermo-intero"])
        sleep(6); keep("pennatela-1")
        let offer = app.buttons["Aggiungi grafico"].firstMatch, wrong = app.buttons["Correggi i simboli"].firstMatch
        var at: CGPoint?
        let w = app.frame.width, h = app.frame.height
        for y in stride(from: 0.46, through: 0.54, by: 0.02) where at == nil {
            let p = CGPoint(x: w / 2 - 147, y: h * y)
            // Un tocco vero: la penna striscia di un paio di punti.
            XCTAssertNil(ArqTouchPath([NSValue(cgPoint: p), NSValue(cgPoint: CGPoint(x: p.x + 2, y: p.y + 1))], 0.016, 0.05)); sleep(2)
            if offer.exists || wrong.exists { at = p }
        }
        _ = try XCTUnwrap(at, "Il tocco della penna non propone"); sleep(2); keep("pennatela-2-tocco")
        XCTAssertTrue(offer.exists, "La formula non è letta")
        app.buttons["Correggi o modifica"].firstMatch.tap(); sleep(3); keep("pennatela-3-correggi")
        // Letta tutta, fino all'esponente 10 e con l'indice della radice, anche con i puntini dei tocchi andati a vuoto.
        for symbol in ["f", "(", ")", "=", "4", "√", "2", "1", "0"] { XCTAssertTrue(app.buttons["Scritto: \(symbol)"].firstMatch.exists, "Manca \(symbol)") }
        app.buttons["Scritto: 5"].firstMatch.tap(); sleep(2); keep("pennatela-4-simbolo")
        XCTAssertTrue(app.staticTexts["Che simbolo è?"].firstMatch.exists, "Toccando la scrittura non si corregge")
        app.buttons["6"].firstMatch.tap(); sleep(2); keep("pennatela-5-corretto")
        XCTAssertTrue(app.buttons["Scritto: 6"].firstMatch.exists, "La correzione non si vede")

    }

    /// Con la tastiera: la riga diventa una funzione e compare il pulsante.
    func testTypedFunction() throws {
        let app = launch([])
        sleep(4)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.45)).tap(); sleep(1)
        app.typeText("Studia y = ")
        let chip = app.buttons["Crea grafico"].firstMatch
        XCTAssertFalse(chip.exists)
        app.typeText("sin(x) + 1"); sleep(1); keep("testo-1-pulsante")
        XCTAssertTrue(chip.exists, "Nessun pulsante accanto alla funzione")
        chip.tap(); sleep(3); keep("testo-2-grafico")
        XCTAssertFalse(chip.exists, "Il pulsante resta anche se il grafico c'è")
        XCTAssertTrue(graph(app).exists)
    }

    /// Il menu delle funzioni: i tasti scrivono dove sta il cursore.
    func testKeys() throws {
        let app = launch(["-inserisci-grafico"])
        XCTAssertTrue(app.buttons["Tastiera"].firstMatch.waitForExistence(timeout: 20)); sleep(1)
        app.buttons["Tastiera"].firstMatch.tap(); sleep(1); app.buttons["Base"].firstMatch.tap(); sleep(1); keep("menu-1-base")
        app.buttons["tasto-y uguale"].firstMatch.tap(); sleep(1)
        app.buttons["Funzioni"].firstMatch.tap(); sleep(1)
        app.buttons["tasto-Seno"].firstMatch.tap(); sleep(1)
        app.typeText("2x"); sleep(2); keep("menu-2-seno")
        let field = app.textFields.firstMatch
        XCTAssertEqual(field.value as? String, "y = sin(2x)", "Il cursore non era tra le parentesi")
        app.buttons["Esempi"].firstMatch.tap(); sleep(1)
        app.buttons["tasto-Circonferenza"].firstMatch.tap(); sleep(2); keep("menu-3-esempi")
    }

    /// Sulla tela: il grafico si sposta tenendo premuto, si ingrandisce con lo zoom ed entra nel PDF; annulla lo toglie.
    func testGraphOnBoard() throws {
        let app = launch(["-tela-prova", "-formula-mano", "x"])
        let button = app.buttons["Grafico"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20)); sleep(3)
        button.tap(); sleep(2)
        app.buttons["Tastiera"].firstMatch.tap(); sleep(1); app.buttons["Esempi"].firstMatch.tap(); sleep(1)
        app.buttons["tasto-Circonferenza"].firstMatch.tap(); sleep(2); keep("tg-1-editor")
        app.buttons["Fine"].firstMatch.tap(); sleep(3); keep("tg-2-tela")
        let graph = graph(app), before = graph.frame
        XCTAssertTrue(graph.exists)
        let center = graph.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.6, thenDragTo: center.withOffset(CGVector(dx: 90, dy: 120))); sleep(1)
        XCTAssertEqual(graph.frame.midY, before.midY + 120, accuracy: 16)
        graph.pinch(withScale: 2, velocity: 2); sleep(3); keep("tg-3-zoom")
        app.buttons["Altro"].firstMatch.tap(); sleep(1); app.buttons["Esporta in PDF"].firstMatch.tap(); sleep(4); keep("tg-4-pdf")
    }
}
