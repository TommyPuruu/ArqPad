import XCTest

/// Le sessioni di studio: carte, quiz, esercizi e simulazione d'esame, dall'inizio alla fine.
final class PadReviewUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func launch(_ material: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova", "-materia"] + (material.map { ["-apri-materiale", $0] } ?? [])
        app.launch()
        return app
    }

    @MainActor
    private func text(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// "Inizia" apre subito la prima carta; quella non saputa torna in fondo al mazzo.
    @MainActor
    func testCards() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["Inizia"].firstMatch.waitForExistence(timeout: 20))
        app.buttons["Inizia"].firstMatch.tap()
        let show = app.buttons["Mostra la risposta"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 5), "Inizia non parte dalla prima carta")
        XCTAssertTrue(text(app, "1 di 2").exists)
        sleep(1); keep("carta-domanda")
        show.tap()
        for title in ["Non la sapevo", "Difficile", "La sapevo"] {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(app.buttons[title].firstMatch.frame.height, 44, title)
        }
        sleep(1); keep("carta-risposta")
        app.buttons["Non la sapevo"].firstMatch.tap()
        for _ in 0..<2 {
            XCTAssertTrue(show.waitForExistence(timeout: 5))
            show.tap()
            XCTAssertTrue(app.buttons["La sapevo"].firstMatch.waitForExistence(timeout: 5))
            app.buttons["La sapevo"].firstMatch.tap()
        }
        XCTAssertTrue(text(app, "Ripasso finito").waitForExistence(timeout: 5))
        XCTAssertTrue(text(app, "2 su 2").exists)
        keep("carte-fine")
        app.buttons["Torna all'inizio"].firstMatch.tap()
        XCTAssertTrue(text(app, "Tutte ripassate").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Tutte le carte"].firstMatch.isEnabled)
        keep("carte-inizio")
        app.buttons["Fine"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Materiali"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testQuiz() throws {
        let app = launch("quiz")
        XCTAssertTrue(text(app, "1 di 1").waitForExistence(timeout: 20))
        sleep(1); keep("quiz")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Infinito'")).firstMatch.tap()
        XCTAssertTrue(text(app, "Spiegazione").waitForExistence(timeout: 5))
        sleep(1); keep("quiz-risposta")
        app.buttons["Vedi il risultato"].firstMatch.tap()
        XCTAssertTrue(text(app, "0 su 1").waitForExistence(timeout: 5))
        XCTAssertTrue(text(app, "Da rivedere").exists)
        XCTAssertFalse(app.buttons["Rispiegami gli errori"].exists, "Sull'iPad il tutor non c'è")
        keep("quiz-fine")
        app.buttons["Rifai il quiz"].firstMatch.tap()
        XCTAssertTrue(text(app, "1 di 1").waitForExistence(timeout: 5))
    }

    @MainActor
    func testExercises() throws {
        let app = launch("exercises")
        let show = app.buttons["Mostra la soluzione"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 20))
        XCTAssertGreaterThanOrEqual(show.frame.height, 44)
        show.tap()
        XCTAssertTrue(text(app, "Soluzione").waitForExistence(timeout: 5))
        sleep(1); keep("esercizi")
        app.buttons["Nascondi la soluzione"].firstMatch.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSimulation() throws {
        let app = launch("simulation")
        XCTAssertTrue(text(app, "1:30:00").waitForExistence(timeout: 20))
        app.buttons["Inizia la prova"].firstMatch.tap()
        XCTAssertTrue(text(app, "1:29:5").waitForExistence(timeout: 5), "Il tempo non scorre")
        app.buttons["Mostra le soluzioni"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Ferma la prova e mostra"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Ferma la prova e mostra"].firstMatch.tap()
        XCTAssertTrue(text(app, "Soluzioni").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Riprendi"].firstMatch.exists)
        sleep(1); keep("simulazione")
        app.buttons["Azzera"].firstMatch.tap()
        XCTAssertTrue(text(app, "1:30:00").waitForExistence(timeout: 5))
    }
}
