import XCTest

/// 1.10: Cast to Screen. The test plays the Mac / PC screen: it opens a room
/// in the cast database (as the viewer does), joins it from the app by typing
/// the code, draws, and reads back what the app sent. Needs the network.
/// With `CAST_DIAG_DIR=<dir>` (TEST_RUNNER_ prefix) the received page is saved
/// as `cast-page.jpg`.
final class CastUITests: XCTestCase {
    private let db = "https://edtools-whiteboard-asia-default-rtdb.asia-southeast1.firebasedatabase.app"
    private var code = ""
    /// `CAST_CODE=<code>` joins a room a real viewer opened (left in place).
    private let viewerCode = ProcessInfo.processInfo.environment["CAST_CODE"]

    override func setUp() {
        continueAfterFailure = false
        let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        code = viewerCode ?? String((0..<6).map { _ in alphabet.randomElement()! })
    }

    override func tearDown() {
        if viewerCode == nil { _ = request("DELETE", "cast/\(code)") }
    }

    func testCastToScreen() throws {
        // The screen opens the room.
        if viewerCode == nil {
            let created = request("PUT", "cast/\(code)", body: ["meta": ["created": [".sv": "timestamp"], "v": 1]])
            XCTAssertEqual(created.status, 200, "could not open a room: \(created.text)")
        }

        let app = XCUIApplication()
        app.launchEnvironment["UITEST_DISABLE_ORIENTATION_LOCK"] = "1"
        app.launchArguments += ["-fingerDrawing", "YES"]
        app.launch()
        let newButton = app.buttons["New Sketch"].firstMatch
        if newButton.waitForExistence(timeout: 8) { newButton.tap() } else { app.buttons["New"].firstMatch.tap() }
        XCTAssertTrue(app.buttons["Create"].waitForExistence(timeout: 5))
        app.buttons["Create"].firstMatch.tap()
        sleep(2)

        // A wrong code is refused with a message.
        // iPad: the Cast button in the top bar; iPhone: Actions → Cast to Screen.
        let barButton = app.buttons["castButton"].firstMatch
        if barButton.waitForExistence(timeout: 2) {
            barButton.tap()
        } else {
            app.buttons["More options"].firstMatch.tap()
            app.buttons["actions-Share"].firstMatch.tap()
            let item = app.buttons["Cast to Screen"].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 3))
            item.tap()
        }
        let field = app.textFields["castCode"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("ZZZZZ2")
        app.buttons["castConnect"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["castError"].waitForExistence(timeout: 15), "a wrong code should show an error")

        // The right code connects and closes the sheet.
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
        field.typeText(code)
        app.buttons["castConnect"].firstMatch.tap()
        let chip = app.buttons["castChip"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 15), "the Casting chip should show once connected")

        // The tablet reports itself and the first page arrives.
        XCTAssertTrue(poll { room in
            (room["tablet"] as? [String: Any])?["on"] as? Bool == true && room["page"] != nil
        }, "the tablet heartbeat and the first page should reach the room")

        // Draw: the page that follows includes the stroke.
        let canvas = app.descendants(matching: .any)["drawingCanvas"].firstMatch
        let target: XCUIElement = canvas.exists ? canvas : app
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
            .press(forDuration: 0.1, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55)),
                   withVelocity: 300, thenHoldForDuration: 0.05)
        var page: [String: Any] = [:]
        XCTAssertTrue(poll { room in
            guard let p = room["page"] as? [String: Any], (p["upto"] as? Int ?? 0) >= 1 else { return false }
            page = p
            return true
        }, "a page including the stroke should arrive")
        let img = try XCTUnwrap(page["img"] as? String)
        let jpeg = try XCTUnwrap(Data(base64Encoded: img))
        XCTAssertGreaterThan(jpeg.count, 2000)
        XCTAssertEqual(page["of"] as? Int, 1)
        XCTAssertGreaterThan(page["w"] as? Double ?? 0, 100)
        if let dir = ProcessInfo.processInfo.environment["CAST_DIAG_DIR"] {
            try jpeg.write(to: URL(fileURLWithPath: dir).appendingPathComponent("cast-page.jpg"))
        }

        // Leave a real viewer showing the result.
        if viewerCode != nil { return }

        // Stop casting from the chip.
        chip.tap()
        let stop = app.buttons["castStop"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        stop.tap()
        XCTAssertTrue(poll { room in (room["tablet"] as? [String: Any])?["on"] as? Bool == false },
                      "stopping should mark the tablet offline")
    }

    // MARK: - REST

    private func poll(timeout: TimeInterval = 20, _ check: ([String: Any]) -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            let r = request("GET", "cast/\(code)")
            if let room = (try? JSONSerialization.jsonObject(with: r.data)) as? [String: Any], check(room) {
                return true
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return false
    }

    private func request(_ method: String, _ path: String, body: Any? = nil) -> (status: Int, data: Data, text: String) {
        var req = URLRequest(url: URL(string: "\(db)/\(path).json")!)
        req.httpMethod = method
        req.timeoutInterval = 15
        if let body { req.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        let done = expectation(description: "\(method) \(path)")
        var result: (Int, Data) = (0, Data())
        URLSession.shared.dataTask(with: req) { data, response, _ in
            result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data ?? Data())
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 20)
        return (result.0, result.1, String(decoding: result.1, as: UTF8.self))
    }
}
