import XCTest

/// Forme della tela e linee tratteggiate, con tocchi veri.
final class PadShapesUITests: XCTestCase {
    @MainActor private lazy var app = XCUIApplication()

    @MainActor private func keep(_ name: String) {
        let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    @MainActor private func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    @MainActor private func drag(_ a: XCUICoordinate, _ b: XCUICoordinate) { a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.1) }

    @MainActor private func open(_ title: String, _ shape: String) {
        app.launchArguments = ["-apri", title, "-crea-prova", "-tela-prova", "-forme", shape, "-schermo-intero"]
        app.launch()
        sleep(3)
    }

    /// Angoli con il punto giallo, poi un vertice spostato, uno nuovo da un lato, uno tolto; "annulla" torna indietro.
    @MainActor func testCornersAndPoints() {
        open("Forme angoli", "rect")
        drag(at(0.095, 0.367), at(0.16, 0.395))
        keep("forme-1angoli")
        app.buttons["Modifica forma"].firstMatch.tap()
        sleep(1)
        drag(at(0.05, 0.4325), at(0.10, 0.47))
        keep("forme-2vertice")
        app.buttons["Annulla"].firstMatch.tap()
        sleep(1)
        keep("forme-3annullato")
        drag(at(0.146, 0.347), at(0.146, 0.31))
        keep("forme-4lato")
        at(0.146, 0.31).doubleTap()
        sleep(1)
        keep("forme-5tolto")
    }

    /// Linea curva con il punto giallo e pannello dello stile.
    @MainActor func testCurve() {
        open("Forme curva", "curva")
        drag(at(0.162, 0.581), at(0.13, 0.72))
        keep("curva-1")
        app.buttons["Raddrizza"].firstMatch.tap()
        sleep(1)
        keep("curva-1dritta")
        app.buttons["Curva"].firstMatch.tap()
        sleep(1)
        keep("curva-1morbida")
        app.buttons["Stile"].firstMatch.tap()
        sleep(1)
        keep("curva-2menu")
        app.buttons["Continua"].firstMatch.tap()
        sleep(1)
        // Il pannello resta aperto dopo una scelta.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inizio'")).firstMatch.tap()
        sleep(1)
        app.buttons["Cerchio"].firstMatch.tap()
        sleep(1)
        keep("curva-3")
    }

    /// Evidenziatore sopra una scritta: un "annulla" toglie solo lui, "ripeti" lo rimette sotto la penna.
    @MainActor func testHighlighterUndo() {
        app.launchArguments = ["-apri", "Annulla evidenziatore", "-crea-prova", "-penna", "-prima-penna", "-schermo-intero", "-poi-strumento", "marker"]
        app.launch()
        sleep(4)
        drag(at(0.2, 0.3), at(0.8, 0.3))
        sleep(6)
        drag(at(0.3, 0.3), at(0.7, 0.3))
        sleep(1)
        keep("evid-1")
        app.buttons["Annulla"].firstMatch.tap()
        sleep(1)
        keep("evid-2annullato")
        app.buttons.matching(NSPredicate(format: "label IN {'Ripeti', 'Ripristina', 'Redo'}")).firstMatch.tap()
        sleep(1)
        keep("evid-3ripetuto")
    }

    /// Penna tratteggiata e punteggiata, annulla e ripeti, e la pagina riaperta.
    @MainActor func testDashedPen() {
        app.launchArguments = ["-apri", "Penna tratteggiata", "-crea-prova", "-penna", "-prima-penna", "-schermo-intero"]
        app.launch()
        sleep(3)
        func line(_ y: Double) { drag(at(0.2, y), at(0.8, y + 0.04)); sleep(1) }
        func choose(_ name: String) {
            // Scrivendo il pannello si chiude da solo: si riapre dal campione del tratto.
            if !app.buttons[name].firstMatch.exists { app.buttons["Tratto"].firstMatch.tap() }
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 5), name)
            keep("tratti-menu")
            app.buttons[name].firstMatch.tap()
            sleep(1)
        }
        choose("Continua")
        line(0.3)
        choose("Tratteggiata")
        line(0.4)
        choose("Punteggiata")
        line(0.5)
        keep("tratti-1")
        app.buttons["Annulla"].firstMatch.tap()
        sleep(1)
        keep("tratti-2annullato")
        app.buttons.matching(NSPredicate(format: "label IN {'Ripeti', 'Ripristina', 'Redo'}")).firstMatch.tap()
        sleep(1)
        keep("tratti-3ripetuto")
        choose("Continua")
        sleep(1)
        app.launchArguments = ["-apri", "Penna tratteggiata", "-schermo-intero"]
        app.launch()
        sleep(3)
        keep("tratti-4riaperto")
    }

    /// La barra della penna sulla tela: pannello, colori, gomma, e la penna che non cambia posto.
    @MainActor func testPenBar() {
        continueAfterFailure = false
        app.launchArguments = ["-apri", "Barra penna", "-crea-prova", "-tela-prova", "-schermo-intero", "-penStyles", "", "-penSelected", "pen"]
        app.launch()
        let start = app.buttons["Scrivi a mano sulla tela"].firstMatch, done = app.buttons["Smetti di scrivere a mano"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        let grip = app.descendants(matching: .any)["maniglia-barra"].firstMatch
        let place = start.frame, side = grip.frame
        start.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        sleep(1)
        XCTAssertEqual(done.frame.midX, place.midX, accuracy: 1, "La penna si è spostata")
        XCTAssertEqual(done.frame.midY, place.midY, accuracy: 1, "La penna si è spostata")
        XCTAssertEqual(grip.frame.midX, side.midX, accuracy: 1, "La barra si è spostata")
        // Ritoccare la penna in mano apre il pannello.
        app.buttons["penna-pen"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Tratteggiata"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Tratteggiata"].firstMatch.tap()
        app.buttons["colore-Rosso"].firstMatch.tap()
        XCTAssertTrue(app.buttons["colore-Rosso"].firstMatch.isSelected)
        sleep(1)
        keep("penna-pannello")
        drag(at(0.2, 0.75), at(0.8, 0.8))
        XCTAssertTrue(app.buttons["Tratteggiata"].firstMatch.waitForNonExistence(timeout: 5), "Scrivendo il pannello resta aperto")
        sleep(1)
        keep("penna-scritto")
        // Un solo "annulla" toglie tutto il tratto.
        app.buttons["Annulla"].firstMatch.tap()
        sleep(1)
        keep("penna-annullato")
        app.buttons["Ripristina"].firstMatch.tap()
        sleep(1)
        keep("penna-ripetuto")
        app.buttons["penna-eraser"].firstMatch.tap()
        app.buttons["Tratto"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Solo dove tocchi"].firstMatch.waitForExistence(timeout: 5))
        keep("penna-gomma")
        app.buttons["Tratto"].firstMatch.tap()
        sleep(1)
        drag(at(0.5, 0.7), at(0.5, 0.85))
        sleep(1)
        keep("penna-cancellato")
        // Un colore con la gomma in mano torna alla penna.
        app.buttons["colore-Nero"].firstMatch.tap()
        XCTAssertTrue(app.buttons["penna-pen"].firstMatch.isSelected)
        app.buttons["penna-pen"].firstMatch.tap()
        app.buttons["Continua"].firstMatch.tap()
        app.buttons["Riduci la barra"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Apri la barra"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        keep("penna-ridotta")
        app.buttons["Apri la barra"].firstMatch.tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
    }
}
