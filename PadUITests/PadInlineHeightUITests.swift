import XCTest

/// L'altezza dei database dentro una pagina: i disegni sotto sono salvati dalla cima della pagina e non devono spostarsi.
final class PadInlineHeightUITests: XCTestCase {
    @MainActor
    func testInlineHeights() throws {
        // Misurate sulla versione di prima del nuovo aspetto.
        try check("Prova tabelle", ["tabella": 589, "bacheca": 917])
        try check("Prova calendario", ["calendario": 980])
        try check("Prova schede", ["schede": 845])
    }

    @MainActor
    private func check(_ title: String, _ expected: [String: Double]) throws {
        let app = XCUIApplication()
        app.launchArguments = ["-apri", title, "-schermo-intero", "-crea-prova", "-tabelle-prova"]
        app.launch()
        for (name, top) in expected.sorted(by: { $0.key > $1.key }) {
            let row = app.textViews.matching(NSPredicate(format: "value == %@", "Sotto \(name)")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20))
            print("ALTEZZA \(name) \(row.frame.minY)")
            XCTAssertEqual(row.frame.minY, top, accuracy: 1.5, "Il testo sotto \(name) si è spostato")
        }
    }
}
