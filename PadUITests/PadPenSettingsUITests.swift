import XCTest

/// Foglio "Strumenti penna" e tela del blocco Disegno.
final class PadPenSettingsUITests: XCTestCase {
    @MainActor
    func testTools() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova strumenti", "-crea-prova", "-strumenti-penna"]
        app.launch()
        let pen = app.switches["Penna"].firstMatch
        XCTAssertTrue(pen.waitForExistence(timeout: 20))
        sleep(1)
        keep("strumenti")

        // Spegnere e riaccendere.
        pen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(pen.value as? String, "0")
        keep("strumenti-spento")
        pen.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertEqual(pen.value as? String, "1")

        // Una penna in più, poi via.
        let add = app.buttons["Aggiungi una penna"].firstMatch
        for _ in 0..<4 where !add.isHittable { app.collectionViews.firstMatch.swipeUp() }
        let extras = app.buttons.matching(identifier: "Togli questa penna")
        // Una prova interrotta può averne lasciata qualcuna.
        while extras.count > 0 { extras.firstMatch.tap(); sleep(1) }
        add.tap()
        XCTAssertTrue(extras.firstMatch.waitForExistence(timeout: 5))
        keep("strumenti-aggiunta")
        extras.firstMatch.tap()
        XCTAssertTrue(extras.firstMatch.waitForNonExistence(timeout: 5))
        keep("strumenti-fondo")

        app.buttons["Fine"].firstMatch.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testDrawingBlock() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova disegno", "-crea-prova", "-disegno-prova"]
        app.launch()
        let block = app.buttons["Disegno"].firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 20))
        keep("disegno-vuoto")
        block.tap()
        let done = app.buttons["Fine"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        sleep(1)
        let area = app.frame.size
        let path = (0...40).map { NSValue(cgPoint: CGPoint(x: (0.25 + Double($0) * 0.012) * area.width, y: (0.35 + sin(Double($0) / 6) * 0.05) * area.height)) }
        XCTAssertNil(ArqTouchPath(path, 0.016, 0))
        let drawn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: app.buttons["Cancella tutto"].firstMatch)
        let result = XCTWaiter.wait(for: [drawn], timeout: 5)
        sleep(1)
        keep("disegno-tela")
        XCTAssertEqual(result, .completed, "Il tratto non c'è")
        done.tap()
        XCTAssertTrue(block.waitForExistence(timeout: 5))
        sleep(1)
        keep("disegno-fatto")
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }
}
