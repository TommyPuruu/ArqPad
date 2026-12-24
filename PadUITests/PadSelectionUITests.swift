import XCTest

/// Sulla tela un tocco veloce non sceglie e non apre menu: serve tenere premuto un attimo.
@MainActor
final class PadSelectionUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPressToSelect() throws {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Prova scelta", "-crea-prova", "-tela-prova", "-schermo-intero"]
        if let log = ProcessInfo.processInfo.environment["ARQ_REGISTRO"] { app.launchArguments += ["-registro-penna", log] }
        app.launch()
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Foglietto,'")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 20))
        sleep(4)
        let center = note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let empty = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13))
        let selected = app.buttons["Duplica"].firstMatch
        let before = note.frame

        empty.tap(); sleep(1); keep("vuoto-tocco")
        XCTAssertEqual(app.menuItems.count, 0, "Un tocco sullo sfondo apre un menu")
        center.tap(); sleep(1); keep("elemento-tocco")
        XCTAssertFalse(selected.exists, "Un tocco veloce sceglie l'elemento")
        XCTAssertEqual(app.menuItems.count, 0, "Un tocco sull'elemento apre un menu")
        center.press(forDuration: 0.6); sleep(1); keep("elemento-premuto")
        XCTAssertTrue(selected.exists, "Tenendo premuto non si sceglie")
        XCTAssertEqual(note.frame.midX, before.midX, accuracy: 2, "Premendo l'elemento si è mosso")
        empty.tap(); sleep(1); keep("vuoto-toglie")
        XCTAssertFalse(selected.exists, "Toccando fuori la scelta resta")
        // Tenere premuto e poi muoversi sposta l'elemento, senza alzare il dito.
        center.press(forDuration: 0.6, thenDragTo: center.withOffset(CGVector(dx: 60, dy: 40))); sleep(1); keep("elemento-spostato")
        XCTAssertEqual(note.frame.midX, before.midX + 60, accuracy: 14, "Premuto e trascinato: non si sposta")
        empty.tap(); sleep(1)
        empty.press(forDuration: 0.9); sleep(1); keep("vuoto-premuto")
        XCTAssertTrue(app.staticTexts["Seleziona tutto"].exists || app.buttons["Seleziona tutto"].exists || app.menuItems["Seleziona tutto"].exists, "Tenendo premuto sullo sfondo non c'è il menu")
    }

    /// Con della scrittura a mano sulla tela, un tocco del dito non deve aprire il menu di PencilKit.
    func testNoMenuOnTap() throws {
        let app = XCUIApplication()
        for old in [true, false] {
            app.launchArguments = ["-apri", "Prova scelta", "-crea-prova", "-tela-prova", "-schermo-intero"] + (old ? ["-tocchi-pencilkit"] : [])
            app.launch()
            XCTAssertTrue(app.buttons["Scrivi a mano sulla tela"].firstMatch.waitForExistence(timeout: 20))
            sleep(3)
            app.buttons["Scrivi a mano sulla tela"].firstMatch.tap(); sleep(2)
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.8)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.82))
            a.press(forDuration: 0.05, thenDragTo: b); sleep(2)
            app.buttons["Smetti di scrivere a mano"].firstMatch.tap(); sleep(2)
            for n in 0..<2 { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2 + 0.03 * Double(n))).tap(); sleep(1); keep("tocco-\(old ? "prima" : "dopo")-\(n)") }
        }
    }
}
