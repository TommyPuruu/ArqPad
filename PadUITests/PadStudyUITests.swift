import XCTest

/// Materiali di studio con le formule dentro le frasi: si aprono, si rispondono e si fotografano.
final class PadStudyUITests: XCTestCase {
    func testFormulasInMaterials() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova", "-materia"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Materiali"].waitForExistence(timeout: 20))
        func open(_ title: String) {
            let row = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            for _ in 0..<4 where !row.isHittable { app.swipeUp() }
            XCTAssertTrue(row.waitForExistence(timeout: 5), title)
            row.tap()
        }
        /// Nessun dollaro o comando LaTeX deve restare scritto a schermo.
        func check(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
            XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '$'")).firstMatch.exists, "\(name): dollari a schermo")
        }
        open("Quiz sui limiti")
        XCTAssertTrue(app.descendants(matching: .any)["1 di 1"].firstMatch.waitForExistence(timeout: 5))
        app.buttons.containing(NSPredicate(format: "label CONTAINS '0'")).allElementsBoundByIndex.last?.tap()
        check("quiz")
        app.buttons["Fine"].firstMatch.tap()
        open("Esercizi")
        app.buttons["Mostra la soluzione"].firstMatch.tap()
        check("esercizi")
        app.buttons["Fine"].firstMatch.tap()
    }
}
