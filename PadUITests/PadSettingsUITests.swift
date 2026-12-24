import XCTest

/// Impostazioni dell'iPad: ogni voce si apre dentro il foglio e si torna indietro.
final class PadSettingsUITests: XCTestCase {
    @MainActor
    func testSettings() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova impostazioni", "-crea-prova", "-impostazioni"]
        app.launch()
        let title = app.navigationBars["Impostazioni"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        for name in ["Automatico", "Chiaro", "Scuro"] { XCTAssertTrue(app.buttons[name].exists, name) }
        sleep(1)
        keep("impostazioni")

        for (row, page, proof) in [("Strumenti penna", "Strumenti penna", "Penna"), ("Barra strumenti", "Barra strumenti", "")] {
            app.buttons[row].firstMatch.tap()
            let bar = app.navigationBars[page]
            XCTAssertTrue(bar.waitForExistence(timeout: 5), page)
            if !proof.isEmpty { XCTAssertTrue(app.switches[proof].firstMatch.waitForExistence(timeout: 5)) }
            sleep(1)
            keep("impostazioni-" + row.lowercased().replacingOccurrences(of: " ", with: "-"))
            bar.buttons.firstMatch.tap()
            XCTAssertTrue(title.waitForExistence(timeout: 5))
        }
        // Anche la barra laterale ha un pulsante con lo stesso nome: qui serve la riga del foglio.
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Non abbinato'")).firstMatch.tap()
        let sync = app.navigationBars["Sincronizza con il Mac"]
        XCTAssertTrue(sync.waitForExistence(timeout: 5))
        sleep(1)
        keep("impostazioni-sincronizza")
        sync.buttons.firstMatch.tap()

        // Il tema cambia subito e si rimette com'era.
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["Scuro"].firstMatch.tap()
        sleep(1)
        keep("impostazioni-scuro")
        app.buttons["Automatico"].firstMatch.tap()
        title.buttons["Fine"].firstMatch.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }
}
