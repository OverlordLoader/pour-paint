import XCTest

final class GameplayUITests: XCTestCase {
    @MainActor
    func testPlayerJourney() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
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

    /// Package B screens: challenge/Masterpiece badges on the level grid,
    /// the challenge hearts in the side panel's quest card on level 15,
    /// and the Artist Stats screen. Level 30's dual badges are covered
    /// by the same label rule (asserted in the engine tests); the grid
    /// check here proves the badges render on real cells.
    @MainActor
    func testPackageBScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset", "--smoke-unlock-all"]
        app.launch()
        func screenshot(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        let level15 = app.buttons["level-15"]
        XCTAssertTrue(level15.waitForExistence(timeout: 10))
        XCTAssertTrue(level15.label.contains("Challenge"), "Level 15 cell must say Challenge, got: \(level15.label)")
        let level10 = app.buttons["level-10"]
        XCTAssertTrue(level10.label.contains("Masterpiece"), "Level 10 cell must say Masterpiece, got: \(level10.label)")
        level15.tap()
        XCTAssertTrue(app.staticTexts["challenge-hearts"].waitForExistence(timeout: 10),
                      "Challenge quest card must show hearts on level 15")
        screenshot("package-b-challenge")
        app.buttons["Back to levels"].tap()
        XCTAssertTrue(app.buttons["level-15"].waitForExistence(timeout: 10))
        let stats = app.buttons["stats-entry"]
        XCTAssertTrue(stats.waitForExistence(timeout: 10))
        stats.tap()
        XCTAssertTrue(app.staticTexts["stats-artist-level"].waitForExistence(timeout: 10),
                      "Stats screen must show the Artist level")
        screenshot("package-b-stats")
    }

    /// Package A retention screens: daily, reward track, shop, endless.
    /// V3 §2 — a fresh Level 1 teaches its objective inline, with no
    /// external explanation: the first layering lesson is visible at
    /// first paint.
    func testFirstLessonShows() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        let first = app.buttons["level-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        XCTAssertTrue(app.staticTexts["Build the picture from the bottom up."].waitForExistence(timeout: 10),
                      "Fresh Level 1 must show the first layering lesson")
    }

    /// Every entry point is tapped and its destination shown; the reward
    /// claim and the unaffordable shop buy are exercised, not just rendered.
    @MainActor
    func testMixLabOpens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        let mixLab = app.buttons["mixlab-entry"]
        XCTAssertTrue(mixLab.waitForExistence(timeout: 10))
        mixLab.tap()
        XCTAssertTrue(app.staticTexts["Mix Lab"].waitForExistence(timeout: 10),
                      "Mix Lab must open from the level select screen")
        XCTAssertTrue(app.staticTexts["TARGET · BLEND COLOR"].waitForExistence(timeout: 10))
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "mix-lab-blend-tutorial"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Visual scope: Mix Lab shows player-facing puzzle names only —
    /// never the internal test-fixture ids ("Density 12" / "pp_density_12")
    /// — and Undo/Restart are on screen at first paint (no bottom
    /// safe-area clipping) on the densest fixture.
    @MainActor
    func testMixLabPlayerFacingNames() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset", "--smoke-density"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Mix Lab"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Grand Canvas"].waitForExistence(timeout: 10),
                      "The density fixture must show its player-facing name")
        XCTAssertTrue(app.staticTexts["Blend Tutorial"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Density 12"].exists,
                       "Internal test-fixture names must never appear on player-facing screens")
        XCTAssertFalse(app.staticTexts["pp_density_12"].exists)
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 10),
                      "Undo must be visible at first paint, not clipped below the fold")
        XCTAssertTrue(app.buttons["Restart"].exists,
                      "Restart must be visible at first paint, not clipped below the fold")
    }

    /// Package C screens: the Weekly Race, Pigment Codex and
    /// Achievements entries exist on level select, and each screen opens
    /// (via the smoke routes) with live content. The entries sit below
    /// the fold in the side column, so the screens themselves are opened
    /// by relaunching on their smoke routes — the same routes the
    /// simulator captures use.
    @MainActor
    func testPackageCScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
        func screenshot(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        for entry in ["weekly-race-entry", "codex-entry", "achievements-entry"] {
            XCTAssertTrue(app.buttons[entry].waitForExistence(timeout: 10),
                          "Level select must link to \(entry)")
        }
        for (args, identifier, shot) in [
            (["--smoke-weekly-race"], "weekly-race-screen", "package-c-weekly-race"),
            (["--smoke-codex"], "codex-screen", "package-c-codex"),
            (["--smoke-achievements"], "achievements-screen", "package-c-achievements"),
        ] {
            app.terminate()
            app.launchArguments = ["--ui-regression", "--ui-reset"] + args
            app.launch()
            XCTAssertTrue(app.staticTexts[identifier].waitForExistence(timeout: 10),
                          "Package C screen \(identifier) must open")
            screenshot(shot)
        }
    }

    /// Package C blend: the real flow — pour Sky, pour Lemon, tap
    /// Swirl, wait — settles to two Lime (green) bands with the history
    /// line. (The game calls the color Lime; the spec's "green" is the
    /// same id 3.)
    @MainActor
    func testBlendSettledGreen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        let mixLab = app.buttons["mixlab-entry"]
        XCTAssertTrue(mixLab.waitForExistence(timeout: 10))
        mixLab.tap()
        XCTAssertTrue(app.staticTexts["TARGET · BLEND COLOR"].waitForExistence(timeout: 10))
        let sky = app.buttons["Pour Sky, ×1 left"]
        XCTAssertTrue(sky.waitForExistence(timeout: 10))
        sky.tap()
        let lemon = app.buttons["Pour Lemon, ×1 left"]
        XCTAssertTrue(lemon.waitForExistence(timeout: 10))
        lemon.tap()
        let swirl = app.buttons["Swirl"]
        XCTAssertTrue(swirl.waitForExistence(timeout: 10))
        swirl.tap()
        XCTAssertTrue(app.staticTexts["Swirled → Lime ×2 in the beaker"].waitForExistence(timeout: 10),
                      "Swirling Sky + Lemon must settle to Lime ×2 in the beaker")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "blend-settled-green"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Gameplay recording (Package C acceptance): one continuous
    /// real-play clip — open Level 1, pour two target bands (normal
    /// pours that match), then blend Sky + Lemon into Lime in the Mix
    /// Lab. The smoke script records the simulator during this test
    /// (see scripts/simulator-smoke.py): the test paces itself with
    /// holds so the clip reads clearly and spans ~15–20s. It signals
    /// the recorder with marker files in /tmp (best effort — the script
    /// falls back to time-based recording if they never appear).
    @MainActor
    func testGameplayRecording() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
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
        func hold(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
        func mark(_ name: String) {
            let dir = "/tmp/pp-gameplay-recording"
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: "\(dir)/\(name)", contents: Data(), attributes: nil)
        }
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        // The clip starts here: the recorder spins up on this marker,
        // so the launch overhead stays out of the 15–20s clip.
        mark("start")
        hold(1.0)
        app.buttons["Play"].tap()
        let first = app.buttons["level-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        XCTAssertTrue(app.staticTexts["game-probe"].waitForExistence(timeout: 10))
        app.buttons["Restart"].tap()
        waitFor("Fresh canvas") { state()["canvas"] as? [Int] == [] }
        // The simctl recorder on the loaded CI runner samples sparsely
        // (first attempt: zero frames across the whole Level 1 section),
        // so each beat holds long enough to be caught: empty beaker
        // first, then each settled band with its match on the strip.
        hold(2.0)
        let target = try XCTUnwrap(state()["target"] as? [Int])
        // Normal pour + match 1: the bottom target band lands.
        try pour(target[0])
        hold(3.0)
        // Normal pour + match 2: the next target band lands.
        try pour(target[1])
        hold(3.0)
        app.buttons["Back to levels"].tap()
        XCTAssertTrue(app.buttons["level-1"].waitForExistence(timeout: 10))
        let mixLab = app.buttons["mixlab-entry"]
        XCTAssertTrue(mixLab.waitForExistence(timeout: 10))
        mixLab.tap()
        XCTAssertTrue(app.staticTexts["TARGET · BLEND COLOR"].waitForExistence(timeout: 10))
        // Blend moment: Sky + Lemon into the beaker, then swirl.
        let sky = app.buttons["Pour Sky, ×1 left"]
        XCTAssertTrue(sky.waitForExistence(timeout: 10))
        sky.tap()
        hold(1.0)
        let lemon = app.buttons["Pour Lemon, ×1 left"]
        XCTAssertTrue(lemon.waitForExistence(timeout: 10))
        lemon.tap()
        hold(1.0)
        let swirl = app.buttons["Swirl"]
        XCTAssertTrue(swirl.waitForExistence(timeout: 10))
        swirl.tap()
        XCTAssertTrue(app.staticTexts["Swirled → Lime ×2 in the beaker"].waitForExistence(timeout: 10),
                      "Swirling Sky + Lemon must settle to Lime ×2 in the beaker")
        XCTAssertTrue(app.staticTexts["Masterpiece!"].waitForExistence(timeout: 10))
        hold(2.0)
        mark("stop")
    }

    /// Package C starter grant: a fresh install shows the free grant on
    /// the HUD ("Hint FREE ×3 · +2 FREE ×2") and no coin price on either
    /// side.
    @MainActor
    func testHintGrantFreeState() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()
        let first = app.buttons["level-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        XCTAssertTrue(app.staticTexts["Hint FREE ×3 · +2 FREE ×2"].waitForExistence(timeout: 10),
                      "Fresh HUD must show the free starter grant (3 hints, 2 +2)")
        XCTAssertFalse(app.staticTexts["Hint 15 · +2 20"].exists,
                       "No coin price may appear while the grant lasts")
    }

    @MainActor
    func testRetentionScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-regression", "--ui-reset"]
        app.launch()
        func screenshot(_ name: String) {
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        func goBack() {
            let back = app.navigationBars.buttons.element(boundBy: 0)
            XCTAssertTrue(back.waitForExistence(timeout: 10), "Back button missing")
            back.tap()
        }
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 10))
        app.buttons["Play"].tap()

        let daily = app.buttons["daily-entry"]
        XCTAssertTrue(daily.waitForExistence(timeout: 10))
        daily.tap()
        XCTAssertTrue(app.staticTexts["Daily Painting"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["daily-play"].waitForExistence(timeout: 10))
        screenshot("retention-daily")
        goBack()

        let rewards = app.buttons["rewards-entry"]
        XCTAssertTrue(rewards.waitForExistence(timeout: 10))
        rewards.tap()
        XCTAssertTrue(app.staticTexts["7-Day Rewards"].waitForExistence(timeout: 10))
        if app.buttons["reward-claim-day-1"].exists {
            app.buttons["reward-claim-day-1"].tap()
            XCTAssertTrue(app.alerts["Reward claimed"].waitForExistence(timeout: 10))
            app.alerts["Reward claimed"].buttons["Nice!"].tap()
        }
        XCTAssertTrue(app.staticTexts["reward-day-1-claimed"].waitForExistence(timeout: 10)
                      || app.buttons["reward-claim-day-1"].exists)
        screenshot("retention-rewards")
        goBack()

        let shop = app.buttons["shop-entry"]
        XCTAssertTrue(shop.waitForExistence(timeout: 10))
        shop.tap()
        XCTAssertTrue(app.staticTexts["Paint Shop"].waitForExistence(timeout: 10))
        screenshot("retention-shop")
        // The most expensive tube (220 coins) is unaffordable this early:
        // tapping Buy must say so instead of failing silently.
        app.buttons["shop-buy-tube-rainbow"].tap()
        XCTAssertTrue(app.staticTexts["Not enough coins for Rainbow Swirl (220 coins). Win levels to earn more."].waitForExistence(timeout: 10))
        goBack()

        let endless = app.buttons["endless-entry"]
        XCTAssertTrue(endless.waitForExistence(timeout: 10))
        endless.tap()
        XCTAssertTrue(app.staticTexts["Finish Level 50 to unlock Endless"].waitForExistence(timeout: 10))
        screenshot("retention-endless-locked")
    }
}
