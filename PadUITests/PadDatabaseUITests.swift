import XCTest

/// Attività e tabelle: viste, filtro, ricerca e una pagina nuova.
final class PadDatabaseUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testViews() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Elenco attività", "-crea-prova", "-attivita-prova"]
        app.launch()

        // Bacheca: le colonne con le loro schede, comandi abbastanza grandi per le dita.
        XCTAssertTrue(app.buttons["Per stato"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Rispondere alle email"].firstMatch.waitForExistence(timeout: 5))
        for name in ["Per stato", "Filtro", "Ordina", "Cerca", "Impostazioni vista", "Nuovo", "Modelli"] {
            XCTAssertGreaterThanOrEqual(app.buttons[name].firstMatch.frame.height, 43.5, name)
        }
        keep("attivita-bacheca")

        app.buttons["Tutte le attività"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Nuova pagina"].firstMatch.waitForExistence(timeout: 5))
        keep("attivita-tabella")

        // Cerca: resta solo la riga giusta.
        app.buttons["Cerca"].firstMatch.tap()
        let search = app.textFields["Cerca…"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("dentista")
        XCTAssertTrue(app.textFields.matching(NSPredicate(format: "value == 'Fare la spesa'")).firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["Cerca"].firstMatch.tap()

        app.buttons["Calendario"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Oggi"].firstMatch.waitForExistence(timeout: 5))
        keep("attivita-calendario")

        // Il pannello del filtro si apre.
        app.buttons["Filtro"].firstMatch.tap()
        XCTAssertTrue(app.popovers.firstMatch.waitForExistence(timeout: 5))
        keep("attivita-filtro")
    }
}
