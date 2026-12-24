import XCTest

/// La Dashboard: esami, filtro, stato degli argomenti e ripasso, sulla materia di prova.
final class PadDashboardUITests: XCTestCase {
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
    func testDashboard() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Esami"].waitForExistence(timeout: 20))
        keep("dashboard")

        // Cambia lo stato del primo argomento e controlla che il segno segua.
        let mark = button(app, startingWith: "Stato di ")
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(mark.frame.height, 43)
        let title = try XCTUnwrap(mark.label.components(separatedBy: ": ").first)
        for status in ["Non capito", "Studiato"] {
            button(app, startingWith: title).tap()
            XCTAssertTrue(app.buttons[status].firstMatch.waitForExistence(timeout: 5))
            app.buttons[status].firstMatch.tap()
            XCTAssertTrue(app.buttons["\(title): \(status)"].waitForExistence(timeout: 5))
        }

        // Il filtro lascia solo gli argomenti in quello stato.
        app.buttons["Filtra per stato"].firstMatch.tap()
        XCTAssertTrue(button(app, startingWith: "Padroneggiato (").waitForExistence(timeout: 5))
        keep("filtro")
        button(app, startingWith: "Padroneggiato (").tap()
        XCTAssertTrue(app.buttons["\(title): Studiato"].waitForNonExistence(timeout: 5))
        app.buttons["Filtra per stato"].firstMatch.tap()
        app.buttons["Tutti gli argomenti"].firstMatch.tap()
        XCTAssertTrue(app.buttons["\(title): Studiato"].waitForExistence(timeout: 5))

        // Ripasso: apre il mazzo e si chiude.
        app.buttons["Inizia"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Fine"].firstMatch.waitForExistence(timeout: 5))
        keep("ripasso")
        app.buttons["Fine"].firstMatch.tap()

        app.buttons["Apri la materia"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Modifica materia"].firstMatch.waitForExistence(timeout: 5))
    }
}
