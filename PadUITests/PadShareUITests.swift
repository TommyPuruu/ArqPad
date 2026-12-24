import XCTest

/// Condividi da Safari, widget sulla schermata Home e penna sui PDF. Solo su richiesta: servono ARQ_WEB (una pagina di
/// prova servita in locale) e ARQ_PDF (un PDF di prova).
final class PadShareUITests: XCTestCase {
    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testShareFromSafari() throws {
        guard let web = ProcessInfo.processInfo.environment["ARQ_WEB"], let url = URL(string: web) else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova"]
        app.launch()
        sleep(4)
        XCUIDevice.shared.press(.home)
        sleep(2)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari")
        XCUIDevice.shared.system.open(url)
        XCTAssertTrue(safari.wait(for: .runningForeground, timeout: 10))
        sleep(4)
        keep("safari")
        let share = safari.buttons.matching(NSPredicate(format: "identifier == 'ShareButton' OR label IN {'Share', 'Condividi'}")).firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.tap()
        sleep(3)
        keep("foglio")
        let ours = safari.descendants(matching: .any).matching(NSPredicate(format: "label == 'ArqPad'")).firstMatch
        if !ours.waitForExistence(timeout: 5) { print(safari.debugDescription) }
        ours.tap()
        sleep(3)
        keep("condividi")
        let pick = safari.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Materia'")).firstMatch
        if pick.exists { pick.tap(); sleep(1); keep("materie"); let option = safari.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Analisi'")).firstMatch; if option.exists { option.tap() } }
        sleep(1)
        safari.buttons["Salva"].firstMatch.tap()
        sleep(3)
        app.launchArguments = []
        app.launch()
        sleep(4)
        let page = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Il teorema di prova'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 8))
        page.tap()
        sleep(3)
        keep("pagina")
    }

    func testWritingOnPDF() throws {
        guard let pdf = ProcessInfo.processInfo.environment["ARQ_PDF"] else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        app.launchArguments = ["-apri", "Penna sul PDF", "-crea-prova", "-pdf-scritto", pdf, "-apri-pdf", "-prima-penna"]
        app.launch()
        sleep(4)
        app.buttons["Scrivi sul PDF"].firstMatch.tap()
        sleep(2)
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        keep("pdf-0")
        at(0.3, 0.5).press(forDuration: 0.05, thenDragTo: at(0.7, 0.55), withVelocity: .slow, thenHoldForDuration: 0)
        keep("pdf-1")
        sleep(1)
        keep("pdf-1b")
        at(0.3, 0.6).press(forDuration: 0.05, thenDragTo: at(0.7, 0.65), withVelocity: .slow, thenHoldForDuration: 0)
        sleep(1)
        keep("pdf-2")
        sleep(2)
        keep("pdf-2b")
        app.buttons["Annulla"].firstMatch.tap()
        sleep(2)
        keep("pdf-3annullato")
        app.buttons["Fine"].firstMatch.tap()
        sleep(3)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Dispensa.pdf'")).firstMatch.tap()
        sleep(3)
        keep("pdf-4riaperto")
    }

    func testWidget() throws {
        guard ProcessInfo.processInfo.environment["ARQ_WIDGET"] != nil else { throw XCTSkip("Solo su richiesta") }
        let app = XCUIApplication()
        app.launchArguments = ["-studio-prova"]
        app.launch()
        sleep(5)
        XCUIDevice.shared.press(.home)
        sleep(3)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2)
        sleep(1)
        keep("home-modifica")
        let edit = home.buttons.matching(NSPredicate(format: "label IN {'Edit', 'Modifica'}")).firstMatch
        if edit.waitForExistence(timeout: 4) { edit.tap(); sleep(1) }
        let add = home.buttons.matching(NSPredicate(format: "label IN {'Add Widget', 'Aggiungi widget'}")).firstMatch
        if add.waitForExistence(timeout: 4) { add.tap(); sleep(3) }
        let search = home.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) { search.tap(); search.typeText("ArqPad"); sleep(3) }
        keep("galleria")
        let ours = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'ArqPad'")).allElementsBoundByIndex.last
        ours?.tap()
        sleep(3)
        keep("widget-piccolo")
        home.swipeLeft()
        sleep(2)
        keep("widget-medio")
        let done = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget' OR label CONTAINS 'Aggiungi widget'")).allElementsBoundByIndex.last
        done?.tap()
        sleep(3)
        XCUIDevice.shared.press(.home)
        sleep(4)
        keep("home-con-widget")
    }
}
