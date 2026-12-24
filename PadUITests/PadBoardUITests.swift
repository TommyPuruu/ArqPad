import XCTest

/// La barra della tela: si aggiunge un elemento, si trascina ai quattro lati e resta dove la si lascia.
final class PadBoardUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testMovableBar() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let base = ["-apri", "Prova barra", "-schermo-intero"]
        app.launchArguments = base + ["-crea-prova", "-tela-prova", "-posto-barra-tela", "bottom"]
        app.launch()
        let grip = app.descendants(matching: .any)["maniglia-barra"].firstMatch
        XCTAssertTrue(grip.waitForExistence(timeout: 20))
        let screen = app.windows.firstMatch.frame
        for name in ["Foglietto", "Testo", "Forme", "Linee", "Immagine", "Scrivi a mano sulla tela"] {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.exists, "Manca \(name)")
            XCTAssertGreaterThanOrEqual(min(button.frame.width, button.frame.height), 43.5, name)
        }
        XCTAssertGreaterThan(grip.frame.midY, screen.height * 0.85)
        keep("tela-basso")

        // Un elemento nuovo: la barra mostra i suoi comandi.
        app.buttons["Foglietto"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Duplica"].firstMatch.waitForExistence(timeout: 5))
        keep("tela-scelto")
        app.buttons["Elimina"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Forme"].firstMatch.waitForExistence(timeout: 5))

        // Ridotta a un'icona e riaperta.
        app.buttons["Riduci la barra"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Forme"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Apri la barra"].firstMatch.exists)
        keep("tela-ridotta")
        app.buttons["Apri la barra"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Forme"].firstMatch.waitForExistence(timeout: 5))

        // Solo tela: spariscono tutti i pulsanti tranne quello per farli tornare.
        app.buttons["Altro"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Zoom: 100%"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Sfondo"].firstMatch.exists)
        app.buttons["Solo tela"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Forme"].firstMatch.waitForNonExistence(timeout: 5))
        let show = app.buttons["Mostra tutti i comandi"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        for name in ["Altro", "Annulla", "Scrivi a mano sulla tela"] { XCTAssertFalse(app.buttons[name].firstMatch.isHittable, name) }
        keep("tela-sola")
        show.tap()
        XCTAssertTrue(app.buttons["Forme"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Altro"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDragBar() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let base = ["-apri", "Prova barra", "-schermo-intero"]
        app.launchArguments = base + ["-crea-prova", "-tela-prova"]
        app.launch()
        let grip = app.descendants(matching: .any)["maniglia-barra"].firstMatch
        XCTAssertTrue(grip.waitForExistence(timeout: 20))
        let screen = app.windows.firstMatch.frame
        func drag(_ x: Double, _ y: Double) {
            grip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)))
        }
        func wait(_ message: String, _ test: @escaping () -> Bool) {
            let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in test() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 6), .completed, message)
        }
        let photo = app.buttons["Immagine"].firstMatch
        drag(0.98, 0.5)
        wait("Non si aggancia a destra") { photo.frame.midX > screen.width * 0.85 && abs(photo.frame.midX - grip.frame.midX) < 4 }
        keep("tela-destra")
        drag(0.5, 0.1)
        wait("Non si aggancia in alto") { photo.frame.midY < screen.height * 0.2 && abs(photo.frame.midY - grip.frame.midY) < 4 }
        keep("tela-alto")
        drag(0.02, 0.5)
        wait("Non si aggancia a sinistra") { photo.frame.midX < screen.width * 0.15 }
        keep("tela-sinistra")

        // Riaprendo l'app resta dove l'ho lasciata.
        app.terminate()
        app.launchArguments = base
        app.launch()
        XCTAssertTrue(grip.waitForExistence(timeout: 20))
        wait("Non ricorda il lato") { photo.frame.midX < screen.width * 0.15 }
        drag(0.5, 0.97)
        wait("Non torna in basso") { photo.frame.midY > screen.height * 0.85 }
    }
}
