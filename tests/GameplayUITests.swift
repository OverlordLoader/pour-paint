import XCTest

final class GameplayUITests: XCTestCase {
    @MainActor
    func testPlayerJourney() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression"]
        app.launch()
        func openFirstLevel() {
            XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
            app.buttons["Play"].tap()
            let first = app.buttons["level-1"]
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            first.tap()
            XCTAssertTrue(app.staticTexts["game-probe"].waitForExistence(timeout: 10))
        }
        func state() -> [String: Any] {
            guard let value = app.staticTexts["game-probe"].value as? String,
                  let data = value.data(using: .utf8),
                  let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
            return result
        }
        func waitFor(_ description: String, _ condition: @escaping () -> Bool) {
            let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 12), .completed, description)
        }
        func pour(_ color: Int) throws {
            waitFor("Input ready") { state()["busy"] as? Bool == false }
            let current = state()
            let supply = try XCTUnwrap(current["supply"] as? [Int])
            let centers = try XCTUnwrap(current["centers"] as? [[Double]])
            let i = try XCTUnwrap(supply.firstIndex(of: color))
            let count = try XCTUnwrap(current["canvas"] as? [Int]).count
            // Real pointer input at the production tube center, not an engine call.
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: centers[i][0], dy: centers[i][1])).tap()
            waitFor("Tap adds one band and animation completes") {
                (state()["canvas"] as? [Int])?.count == count + 1 && state()["busy"] as? Bool == false
            }
        }
        func screenshot(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        openFirstLevel()
        app.buttons["Restart"].tap()
        waitFor("Fresh canvas") { state()["canvas"] as? [Int] == [] }
        let target = try XCTUnwrap(state()["target"] as? [Int])
        try pour(target[0])
        app.buttons["Undo"].tap()
        waitFor("Undo clears canvas") { state()["canvas"] as? [Int] == [] }
        try pour(target[0])
        screenshot("actual-touch-pour")
        app.terminate()
        app.launch()
        openFirstLevel()
        waitFor("Relaunch restores first band") { state()["canvas"] as? [Int] == [target[0]] }
        app.buttons["Undo"].tap()
        waitFor("Restored undo history works") { state()["canvas"] as? [Int] == [] }
        for color in target { try pour(color) }
        XCTAssertTrue(app.staticTexts["Masterpiece!"].waitForExistence(timeout: 10))
        screenshot("actual-touch-win")
        app.buttons["Next"].tap()
        waitFor("Next opens fresh level two") { state()["level"] as? Int == 2 && state()["canvas"] as? [Int] == [] }
        app.buttons["Back to levels"].tap()
        XCTAssertTrue(app.buttons["level-2"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Masterpiece!"].exists)
        screenshot("returned-to-levels")
    }
}
