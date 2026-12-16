import XCTest

@MainActor
final class FrameflowUITests: XCTestCase {
    func testCaptureWelcomeVideoAndMusic() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()

        let window = app.windows.firstMatch
        let open = app.buttons["welcome-open-file"]
        guard open.waitForExistence(timeout: 6) else {
            if window.exists { capture("welcome-diagnostic", window: window) }
            XCTFail(app.debugDescription)
            return
        }
        capture("01-welcome", window: window)

        let fixtures = try XCTUnwrap(Bundle(for: Self.self).resourceURL?
            .appendingPathComponent("InterfaceFixtures", isDirectory: true))
        app.typeKey("o", modifierFlags: [.command, .shift])
        choose(fixtures, in: app)

        let video = app.buttons["queue-After Dusk.mp4"]
        XCTAssertTrue(video.waitForExistence(timeout: 6))
        video.click()

        let playPause = app.buttons["play-pause"]
        expect(playPause, label: "Pause")
        playPause.click()
        expect(playPause, label: "Play")

        let queueToggle = app.buttons["queue-toggle"]
        queueToggle.click()
        XCTAssertFalse(video.exists)
        capture("02-video", window: window)

        window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.43)).doubleClick()
        let fullscreen = app.buttons["fullscreen"]
        expect(fullscreen, label: "Exit Fullscreen")
        app.typeKey(.escape, modifierFlags: [])
        expect(fullscreen, label: "Enter Fullscreen")

        let rate = app.buttons["rate"]
        rate.click()
        let preset = app.buttons["preset-1.5"]
        XCTAssertTrue(preset.waitForExistence(timeout: 5))
        preset.click()
        let reset = app.descendants(matching: .any).matching(identifier: "rate-reset").firstMatch
        let currentRate = app.staticTexts["rate-current"]
        XCTAssertTrue(currentRate.waitForExistence(timeout: 5), app.debugDescription)
        expectValue(currentRate, "1.5×")
        XCTAssertTrue(reset.exists, app.debugDescription)
        reset.click()
        expectValue(currentRate, "1×")
        app.typeKey(.escape, modifierFlags: [])
        if reset.exists {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.37)).click()
        }
        XCTAssertFalse(reset.exists)

        let musicTitle = app.staticTexts["music-title"]
        app.buttons["next"].click()
        XCTAssertTrue(musicTitle.waitForExistence(timeout: 5), app.debugDescription)
        let metadataVisible = app.staticTexts["music-byline"].waitForExistence(timeout: 5)
        queueToggle.click()
        capture("03-music", window: window)
        XCTAssertTrue(metadataVisible, app.debugDescription)
    }

    private func choose(_ url: URL, in app: XCUIApplication) {
        let open = app.buttons["Open"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        app.typeKey("g", modifierFlags: [.command, .shift])
        app.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
    }

    private func expect(_ element: XCUIElement, label: String) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label == %@", label),
                                                     object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 6), .completed)
    }

    private func expectValue(_ element: XCUIElement, _ value: String) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value == %@", value),
                                                     object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func capture(_ name: String, window: XCUIElement) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
