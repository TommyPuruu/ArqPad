import XCTest

/// La barra laterale: voci fisse, cartelle che si aprono, preferiti e azioni della pagina.
final class PadSidebarUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testSidebar() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova", "-padSidebarFavoritesOpen", "YES", "-padSidebarPagesOpen", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Esami"].waitForExistence(timeout: 20))
        let side = app.collectionViews.firstMatch

        // La freccia apre la cartella senza cambiare schermata.
        let folder = side.cells.containing(.staticText, identifier: "Scuola").firstMatch
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(folder.frame.height, 43)
        if folder.buttons["Apri sottopagine"].exists {
            let arrow = folder.buttons["Apri sottopagine"]
            XCTAssertGreaterThanOrEqual(arrow.frame.height, 43)
            arrow.tap()
        }
        XCTAssertTrue(side.staticTexts["Compiti"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Esami"].exists)
        keep("barra-dashboard")

        // Un tocco sulla riga apre la pagina.
        side.staticTexts["Compiti"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Esami"].waitForNonExistence(timeout: 5))
        keep("barra-pagina")

        // Tenendo premuto ci sono le azioni della pagina.
        side.staticTexts["Compiti"].firstMatch.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Rinomina"].firstMatch.waitForExistence(timeout: 5))
        keep("barra-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.9)).tap()

        side.staticTexts["Home"].firstMatch.tap()
        XCTAssertTrue(side.staticTexts["Eliminati di recente"].firstMatch.exists || side.cells.count > 5)
        keep("barra-home")
    }
}
