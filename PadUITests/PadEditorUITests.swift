import XCTest

/// La pagina: barra di scrittura in basso, pannello del formato, inserimenti, penna.
final class PadEditorUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func isOn(_ element: XCUIElement) -> Bool {
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: element)], timeout: 3) == .completed
    }

    @MainActor
    func testWriteBar() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova editor", "-crea-prova"]
        app.launch()
        let format = app.buttons["Formato"].firstMatch
        XCTAssertTrue(format.waitForExistence(timeout: 20))
        for name in ["Formato", "Elenco di attività", "Tabella", "Allega", "Registrazione", "Inserisci", "Scrivi a mano sulla pagina"] {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.exists, "Manca \(name)")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, name)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, name)
        }
        format.tap()
        XCTAssertTrue(app.buttons["barra-Grassetto"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["barra-Grassetto"].firstMatch.isEnabled, "Senza cursore il grassetto non ha dove andare")

        // Stile del paragrafo, poi il testo: grassetto e colore per ciò che si scrive.
        app.buttons["Intestazione"].firstMatch.tap()
        XCTAssertTrue(isOn(app.buttons["Intestazione"].firstMatch))
        app.typeText("Capitolo primo")
        app.typeText("\n")
        sleep(1)
        app.buttons["Corpo"].firstMatch.tap()
        app.buttons["barra-Grassetto"].firstMatch.tap()
        XCTAssertTrue(isOn(app.buttons["barra-Grassetto"].firstMatch))
        app.typeText("Importante ")
        app.buttons["barra-Grassetto"].firstMatch.tap()
        app.buttons["Verde"].firstMatch.tap()
        XCTAssertTrue(isOn(app.buttons["Verde"].firstMatch))
        app.typeText("in verde")
        app.buttons["Nessun colore"].firstMatch.tap()
        app.typeText(" e normale\n")
        app.buttons["Elenco puntato"].firstMatch.tap()
        XCTAssertTrue(isOn(app.buttons["Elenco puntato"].firstMatch))
        app.typeText("Uno")
        keep("editor-formato")
        app.buttons["Elenco puntato"].firstMatch.tap()
        XCTAssertTrue(isOn(app.buttons["Corpo"].firstMatch), "Lo stesso pulsante spegne l'elenco")
        format.tap()
        XCTAssertTrue(app.buttons["barra-Grassetto"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.textViews.matching(NSPredicate(format: "value == 'Importante in verde e normale'")).firstMatch.exists)

        // Con "/" il menu dei blocchi prende il posto della barra, che poi torna.
        app.typeText(" /")
        XCTAssertTrue(format.waitForNonExistence(timeout: 5), "La barra copre il menu dei blocchi")
        keep("editor-slash")
        app.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(format.waitForExistence(timeout: 5))

        // Riaperta, la pagina è come la si è scritta: tutta la parola in grassetto, non solo la prima lettera.
        app.launchArguments = ["-apri", "Prova editor"]
        app.launch()
        XCTAssertTrue(format.waitForExistence(timeout: 20))
        sleep(1)
        keep("editor-riaperto")
        app.textViews.matching(NSPredicate(format: "value BEGINSWITH 'Importante'")).firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 60, dy: 0)).tap()
        format.tap()
        XCTAssertTrue(isOn(app.buttons["barra-Grassetto"].firstMatch), "Il grassetto si è perso")
        format.tap()

        // Menu: allega e inserisci.
        app.buttons["Allega"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Immagine"].firstMatch.waitForExistence(timeout: 5))
        keep("editor-allega")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).tap()
        app.buttons["Inserisci"].firstMatch.tap()
        keep("editor-inserisci")
        XCTAssertTrue(app.collectionViews.buttons.firstMatch.waitForExistence(timeout: 5))
    }

    /// Righe scritte in fondo: il cursore resta sopra la barra.
    @MainActor
    func testCaretAboveBar() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova righe", "-crea-prova", "-righe-prova"]
        app.launch()
        let task = app.buttons["Elenco di attività"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 20))
        // Venti righe ci sono già: si va avanti dall'ultima.
        let twentieth = app.textViews.matching(NSPredicate(format: "value == 'Riga 20'")).firstMatch
        XCTAssertTrue(twentieth.waitForExistence(timeout: 5))
        twentieth.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 70, dy: 0)).tap()
        for line in 21...24 {
            app.typeText("\n")
            app.typeText("Riga \(line)")
        }
        sleep(1)
        keep("editor-righe")
        let last = app.textViews.matching(NSPredicate(format: "value == 'Riga 24'")).firstMatch
        XCTAssertTrue(last.exists)
        XCTAssertLessThanOrEqual(last.frame.maxY, task.frame.minY, "L'ultima riga è sotto la barra")
    }

    /// Scritto più in fretta di quanto la pagina disegni le righe: niente si mescola e niente si perde.
    @MainActor
    func testFastTyping() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova veloce", "-crea-prova"]
        app.launch()
        let task = app.buttons["Elenco di attività"].firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 20))
        task.tap()
        app.typeText((1...16).map { "Riga \($0)" }.joined(separator: "\n"))
        sleep(2)
        keep("editor-veloce")
        let written = app.textViews.allElementsBoundByIndex.compactMap { $0.value as? String }.filter { $0.contains("iga") || $0.contains("R") }
        XCTAssertEqual(written, (1...16).map { "Riga \($0)" })
    }

    /// Il testo resta anche se l'app viene chiusa di colpo poco dopo l'ultima lettera.
    @MainActor
    func testSavedSoonAfterTyping() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova salva", "-crea-prova"]
        app.launch()
        let text = app.buttons["Elenco di attività"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        text.tap()
        app.typeText("Da ritrovare")
        sleep(3)
        app.terminate()
        app.launchArguments = ["-apri", "Prova salva"]
        app.launch()
        XCTAssertTrue(app.textViews.matching(NSPredicate(format: "value == 'Da ritrovare'")).firstMatch.waitForExistence(timeout: 20))
    }

    /// Le due finestrelle delle formule, in chiaro e in scuro: "Fine" si legge e le chiude.
    @MainActor
    func testEquationEditors() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova formule", "-crea-prova"]
        defer { XCUIDevice.shared.appearance = .light }
        for (name, look) in [("chiaro", XCUIDevice.Appearance.light), ("scuro", .dark)] {
            XCUIDevice.shared.appearance = look
            app.launch()
            let list = app.buttons["Elenco di attività"].firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 20))
            for (kind, query) in [("blocco", "/equazione"), ("riga", "/equazione")] {
                if kind == "blocco" { list.tap() } else { app.launch(); XCTAssertTrue(list.waitForExistence(timeout: 20)); list.tap() }
                app.typeText(query)
                sleep(1)
                keep("menu-\(kind)-\(name)")
                if kind == "blocco" { app.typeText("\n") } else { app.staticTexts["Equazione in linea"].firstMatch.tap() }
                let done = app.buttons["Fine"].firstMatch
                XCTAssertTrue(done.waitForExistence(timeout: 5), "\(kind) \(name)")
                app.typeText("x^2+1")
                sleep(2)
                keep("formula-\(kind)-\(name)")
                done.tap()
                XCTAssertTrue(done.waitForNonExistence(timeout: 5))
            }
        }
    }

    /// La penna dal pulsante: barra laterale chiusa, "Fine", e tutto torna com'era.
    @MainActor
    func testPen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // Prima i dati di prova, poi la pagina.
        app.launchArguments = ["-studio-prova"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Esami"].waitForExistence(timeout: 20))
        app.launchArguments = ["-apri", "Derivate"]
        app.launch()
        let pen = app.buttons["Scrivi a mano sulla pagina"].firstMatch
       
        XCTAssertTrue(pen.waitForExistence(timeout: 20))
        sleep(1)
        keep("editor-pagina")
        XCTAssertTrue(app.buttons["Schermo intero"].firstMatch.exists)
        pen.tap()
        let done = app.buttons["Smetti di scrivere a mano"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Esci da schermo intero"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(pen.waitForNonExistence(timeout: 5), "La barra di scrittura lascia il posto a quella della penna")
        sleep(3)
        keep("editor-penna")
        for name in ["Annulla", "Ripristina", "Tratto"] { XCTAssertTrue(app.buttons[name].firstMatch.isHittable, name) }
        done.tap()
        XCTAssertTrue(pen.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Schermo intero"].firstMatch.waitForExistence(timeout: 5), "La barra laterale non è tornata")

        // Pressione lunga: gli strumenti della penna.
        pen.press(forDuration: 1.2)
        let tools = app.buttons["Personalizza strumenti penna…"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 5))
        tools.tap()
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 5))
    }
}
