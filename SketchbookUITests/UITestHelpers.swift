import XCTest

extension XCTestCase {
    /// Open the Layers panel. iPhone: the top-bar Layers button. iPad: the
    /// Layers tab in the side panel (expanding the panel first if needed).
    func openLayers(_ app: XCUIApplication) {
        let layers = app.buttons["Layers"].firstMatch
        if !layers.exists {
            let show = app.buttons["Show panel"].firstMatch
            if show.waitForExistence(timeout: 2) { show.tap() }
        }
        XCTAssertTrue(layers.waitForExistence(timeout: 3), "no Layers control")
        layers.tap()
    }
}
