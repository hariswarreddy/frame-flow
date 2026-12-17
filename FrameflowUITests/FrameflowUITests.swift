import XCTest

@MainActor
final class FrameflowUITests: XCTestCase {
    func testCaptureWelcomeVideoAndMusic() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FRAMEFLOW_UI_TEST_HISTORY"] = UUID().uuidString
        app.launch()

        let window = app.windows.firstMatch
        let open = app.buttons["welcome-open-file"]
        guard open.waitForExistence(timeout: 6) else {
            if window.exists { capture("welcome-diagnostic", window: window) }
            XCTFail(app.debugDescription)
            return
        }
        capture("01-welcome", window: window)

        let fixtures = try copyFixturesForPicker()
        defer { try? FileManager.default.removeItem(at: fixtures) }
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

    func testNavigationHoverShortcutsAndHistory() throws {
        try verifyNavigation(captureScreenshots: true)
    }

    func testPhase8PlaybackChromeAndTimeline() throws {
        try verifyNavigation(captureScreenshots: false)
    }

    private func verifyNavigation(captureScreenshots: Bool) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FRAMEFLOW_UI_TEST_HISTORY"] = UUID().uuidString
        app.launch()

        let window = app.windows.firstMatch
        let fixtures = try copyFixturesForPicker()
        defer { try? FileManager.default.removeItem(at: fixtures) }
        app.typeKey("o", modifierFlags: [.command, .shift])
        choose(fixtures, in: app)
        let video = app.buttons["queue-After Dusk.mp4"]
        XCTAssertTrue(video.waitForExistence(timeout: 6))
        video.click()
        let playPause = app.buttons["play-pause"]
        expect(playPause, label: "Pause")

        if !captureScreenshots {
            let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: playPause)
            XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 7), .completed)
            XCTAssertFalse(app.buttons["queue-toggle"].exists)
            app.typeKey("m", modifierFlags: [])
            XCTAssertFalse(playPause.exists)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.32)).hover()
            expect(playPause, label: "Pause")
            expect(app.buttons["mute"], label: "Unmute")
        }

        let timeline = app.sliders["timeline"]
        let time = app.staticTexts["playback-current-time"]
        let preview = app.descendants(matching: .any).matching(identifier: "timeline-preview").firstMatch
        let beforeHover = seconds(time.value)
        let hoverStarted = ContinuousClock.now
        for fraction in [0.18, 0.5, 0.87] {
            timeline.coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5)).hover()
        }
        XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
        let afterHover = seconds(time.value)
        let elapsed = hoverStarted.duration(to: .now).components
        let allowed = Int(elapsed.seconds) + 2
        XCTAssertGreaterThanOrEqual(beforeHover, 0)
        XCTAssertGreaterThanOrEqual(afterHover, beforeHover)
        XCTAssertLessThanOrEqual(afterHover - beforeHover, allowed, "Hover must only allow normal playback advancement.")
        expect(playPause, label: "Pause")
        if captureScreenshots { capture("04-timeline-preview", window: window) }

        app.buttons["fullscreen"].click()
        expect(app.buttons["fullscreen"], label: "Exit Fullscreen")
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).hover()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertTrue(window.frame.contains(preview.frame))
        if !captureScreenshots {
            XCTAssertFalse(app.buttons["queue-toggle"].exists)
            app.typeKey("b", modifierFlags: .command)
            XCTAssertTrue(app.textFields["queue-search"].waitForExistence(timeout: 5))
            app.typeKey("b", modifierFlags: .command)
            XCTAssertFalse(app.textFields["queue-search"].exists)
        }
        if captureScreenshots { capture("05-fullscreen-preview", window: window) }
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.22)).hover()
        app.typeKey(.escape, modifierFlags: [])
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.22)).hover()
        expect(app.buttons["fullscreen"], label: "Enter Fullscreen")
        if !captureScreenshots { return }

        app.typeKey("f", modifierFlags: .command)
        let search = app.textFields["queue-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.typeText("Dusk")
        XCTAssertTrue(video.exists)
        XCTAssertFalse(app.buttons["queue-Golden Hour.mp3"].exists)
        expect(playPause, label: "Pause")
        search.typeKey("a", modifierFlags: .command)
        search.typeKey(.delete, modifierFlags: [])
        if captureScreenshots { capture("06-media-queue", window: window) }
        app.typeKey("b", modifierFlags: .command)
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.46, dy: 0.40)).click()
        app.typeKey("k", modifierFlags: [])
        expect(playPause, label: "Play")
        app.typeKey("4", modifierFlags: [])
        let sought = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let value = MainActor.assumeIsolated { self.seconds(time.value) }
            return value >= 13 && value <= 15
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [sought], timeout: 5), .completed,
                       "Position after pressing 4: \(String(describing: time.value))")
        app.terminate()

        app.launch()
        let resume = app.descendants(matching: .any).matching(identifier: "continue-After Dusk.mp4").firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 7), app.debugDescription)
        if captureScreenshots { capture("07-playback-history", window: app.windows.firstMatch) }
        resume.click()
        expect(app.buttons["play-pause"], label: "Pause")
        XCTAssertGreaterThanOrEqual(seconds(app.staticTexts["playback-current-time"].value), 13)

        let reopenedWindow = app.windows.firstMatch
        reopenedWindow.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.3)).click()
        app.typeKey(.rightArrow, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["music-title"].waitForExistence(timeout: 5))
        app.typeKey("m", modifierFlags: [])
        expect(app.buttons["mute"], label: "Unmute")
        app.typeKey(.leftArrow, modifierFlags: .command)
        expect(app.buttons["play-pause"], label: "Pause")
        XCTAssertFalse(app.staticTexts["music-title"].exists)
    }

    func testCaptureAudioStudioWithLivePreset() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FRAMEFLOW_UI_TEST_HISTORY"] = UUID().uuidString
        app.launch()
        let fixtures = try copyFixturesForPicker()
        defer { try? FileManager.default.removeItem(at: fixtures) }
        app.typeKey("o", modifierFlags: [.command, .shift])
        choose(fixtures, in: app)

        let audio = app.buttons["queue-Golden Hour.mp3"]
        XCTAssertTrue(audio.waitForExistence(timeout: 6))
        audio.click()
        XCTAssertTrue(app.staticTexts["music-title"].waitForExistence(timeout: 5))

        let button = app.buttons["audio-studio"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.click()

        let panel = app.windows.containing(.any, identifier: "studio-eq").firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 6), app.debugDescription)
        let presets = panel.descendants(matching: .any).matching(identifier: "studio-presets").firstMatch
        XCTAssertTrue(presets.waitForExistence(timeout: 5))
        presets.click()
        let cinema = app.menuItems["Cinema"].firstMatch
        XCTAssertTrue(cinema.waitForExistence(timeout: 5), app.debugDescription)
        cinema.click()

        let band = panel.sliders["studio-band-63"]
        XCTAssertTrue(band.waitForExistence(timeout: 5))
        XCTAssertTrue(panel.descendants(matching: .any).matching(identifier: "studio-dialogue").firstMatch.exists)
        capture("08-audio-studio", window: panel)

        panel.descendants(matching: .any).matching(identifier: "studio-amplification").firstMatch.click()
        let consent = app.buttons["Enable Amplification"].firstMatch
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        consent.click()
        let gain = panel.sliders["studio-volume"]
        gain.adjust(toNormalizedSliderPosition: 0.75)
        let amplified = panel.staticTexts["Amplified"]
        XCTAssertTrue(amplified.waitForExistence(timeout: 5), panel.debugDescription)
        capture("09-audio-studio-amplified", window: panel)
    }

    private func seconds(_ value: Any?) -> Int {
        guard let text = value as? String else { return -1 }
        let parts = text.split(separator: ":")
        guard parts.count >= 2 else { return -1 }
        let digits = parts.compactMap { Int($0) }
        guard digits.count == parts.count else { return -1 }
        return digits.reduce(0) { $0 * 60 + $1 }
    }

    private func copyFixturesForPicker() throws -> URL {
        let source = try XCTUnwrap(Bundle(for: Self.self).resourceURL?
            .appendingPathComponent("InterfaceFixtures", isDirectory: true))
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent("FrameflowTest-" + UUID().uuidString.prefix(8), isDirectory: true)
        try FileManager.default.copyItem(at: source, to: target)
        return target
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
