import XCTest

/// La pagina della materia: ripasso, materiali, stato e filtro degli argomenti, ritorno alla Dashboard.
final class PadSubjectUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func button(_ app: XCUIApplication, startingWith text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    @MainActor
    func testSubject() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova", "-materia"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Materiali"].waitForExistence(timeout: 20))
        keep("materia")

        // Un materiale si apre e si chiude.
        let quiz = button(app, startingWith: "Quiz sui limiti")
        XCTAssertGreaterThanOrEqual(quiz.frame.height, 44)
        quiz.tap()
        XCTAssertTrue(app.buttons["Fine"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Fine"].firstMatch.tap()
        app.buttons["Inizia"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Fine"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Fine"].firstMatch.tap()

        // Filtro: resta solo l'argomento non capito.
        XCTAssertTrue(app.buttons["Filtra per stato"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Filtra per stato"].firstMatch.tap()
        XCTAssertTrue(button(app, startingWith: "Non capito (").waitForExistence(timeout: 5))
        button(app, startingWith: "Non capito (").tap()
        XCTAssertTrue(app.buttons["Stato di Derivate: Studiato"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Stato di Integrali: Non capito"].exists)
        keep("materia-filtro")
        app.buttons["Filtra per stato"].firstMatch.tap()
        app.buttons["Tutti gli argomenti"].firstMatch.tap()

        // Modifica: il foglio si apre e si chiude.
        app.buttons["Modifica materia"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Pagine degli appunti"].waitForExistence(timeout: 5))
        app.buttons["Fine"].firstMatch.tap()

        // Freccia in alto: torna alla Dashboard.
        let back = app.navigationBars.buttons["Dashboard"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(app.staticTexts["Esami"].waitForExistence(timeout: 5))
    }
}
