import XCTest

@MainActor
final class EditorWorkspaceScreenshotTests: XCTestCase {
    func testWorkspaceFitsPortraitAndLandscapeAndCapturesScreenshots() throws {
        let app = XCUIApplication()
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launchArguments = ["-flow.onboarding.completed", "YES", "-flow.customization.reduceMotion", "YES"]
        app.launch()

        for _ in 0..<3 {
            let continueButton = app.buttons["Continue"]
            if continueButton.waitForExistence(timeout: 1) {
                continueButton.tap()
                continue
            }
            let startCreating = app.buttons["Start Creating"]
            if startCreating.waitForExistence(timeout: 1) {
                startCreating.tap()
            }
            break
        }

        let createProject = app.buttons["New project"]
        XCTAssertTrue(createProject.waitForExistence(timeout: 20), "The home navigation dock did not appear.")
        createProject.tap()

        let projectName = app.textFields.matching(
            NSPredicate(format: "placeholderValue CONTAINS[c] %@", "Untitled Project")
        ).firstMatch
        XCTAssertTrue(projectName.waitForExistence(timeout: 10), "The new-project sheet did not appear.")
        projectName.tap()
        projectName.typeText("P0 Workspace")
        let keyboardDone = app.keyboards.buttons.matching(
            NSPredicate(format: "label == 'Done' OR label == 'Return'")
        ).firstMatch
        if keyboardDone.waitForExistence(timeout: 2) { keyboardDone.tap() }

        let createComposition = app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] %@", "Create Composition")
        ).firstMatch
        XCTAssertTrue(createComposition.waitForExistence(timeout: 10), "The create-composition action is unavailable.")
        createComposition.tap()

        let header = element("editor.workspace.header", in: app)
        let preview = element("editor.preview.canvas", in: app)
        let composition = element("editor.preview.composition", in: app)
        let transport = element("editor.transport", in: app)
        let timelineHeader = element("editor.timeline.header", in: app)
        let timeline = element("editor.timeline.panel", in: app)
        let bottomDock = element("editor.bottomDock", in: app)

        XCTAssertTrue(header.waitForExistence(timeout: 10), "The editor header is missing.")
        XCTAssertTrue(preview.waitForExistence(timeout: 25), "The editor preview did not load.")
        XCTAssertTrue(composition.waitForExistence(timeout: 10), "The composition surface is missing.")
        assertCompositionCentered(composition, within: preview)
        XCTAssertTrue(transport.waitForExistence(timeout: 10), "The transport row is missing.")
        XCTAssertTrue(timelineHeader.waitForExistence(timeout: 10), "The timeline header is missing.")
        XCTAssertTrue(timeline.waitForExistence(timeout: 10), "The timeline panel is missing.")
        XCTAssertTrue(bottomDock.waitForExistence(timeout: 10), "The editor bottom dock is missing.")

        assertWorkspaceDoesNotOverlap(
            app: app,
            header: header,
            preview: preview,
            transport: transport,
            timelineHeader: timelineHeader,
            timeline: timeline,
            bottomDock: bottomDock
        )
        attachScreenshot(named: "Flow-Editor-Portrait-Empty", from: app)

        let shapesTool = app.buttons["Shapes"]
        XCTAssertTrue(shapesTool.waitForExistence(timeout: 10), "The Shapes tool is unavailable.")
        shapesTool.tap()
        let addSquare = app.buttons["Add Square shape layer"]
        XCTAssertTrue(addSquare.waitForExistence(timeout: 10), "The shape picker did not present its supported square shape.")
        addSquare.tap()

        let transformAction = app.buttons["Transform"]
        XCTAssertTrue(transformAction.waitForExistence(timeout: 10), "The selected-layer action dock did not appear.")
        attachScreenshot(named: "Flow-Editor-Portrait-Selected-Layer", from: app)

        let playButton = element("editor.playPause", in: app)
        XCTAssertTrue(playButton.waitForExistence(timeout: 10), "The playback control is missing.")
        playButton.tap()
        let pauseButton = app.buttons["Pause"]
        XCTAssertTrue(pauseButton.waitForExistence(timeout: 5), "Playback did not enter the playing state.")
        let playhead = element("editor.timeline.playhead", in: app)
        let rulerLane = element("editor.timeline.rulerLane", in: app)
        XCTAssertTrue(playhead.waitForExistence(timeout: 5), "The timeline playhead is not exposed.")
        XCTAssertTrue(rulerLane.waitForExistence(timeout: 5), "The timeline ruler lane is not exposed.")
        XCTAssertEqual(playhead.frame.midX, rulerLane.frame.midX, accuracy: 2, "Playback must keep the playhead at the ruler centre.")
        attachScreenshot(named: "Flow-Editor-Portrait-Playback", from: app)
        playButton.tap()
        XCTAssertTrue(app.buttons["Play"].waitForExistence(timeout: 5), "Playback did not pause.")

        transformAction.tap()
        let transformPanel = element("editor.layerTransform.panel", in: app)
        XCTAssertTrue(transformPanel.waitForExistence(timeout: 10), "The Move & Transform inspector did not open.")
        XCTAssertTrue(
            app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Move & Transform")
            ).firstMatch.exists
        )
        attachScreenshot(named: "Flow-Editor-Portrait-Transform-Inspector", from: app)
        app.buttons["Close transform panel"].tap()
        XCTAssertTrue(transformAction.waitForExistence(timeout: 5), "Closing the inspector must preserve the selected layer.")

        let timelineSize = element("editor.timeline.sizeMode", in: app)
        timelineSize.tap()
        let expandedMode = app.buttons["Expanded"]
        XCTAssertTrue(expandedMode.waitForExistence(timeout: 5), "The expanded timeline mode is unavailable.")
        expandedMode.tap()
        XCTAssertTrue(transformAction.waitForExistence(timeout: 5), "Expanding the timeline must preserve layer selection.")
        attachScreenshot(named: "Flow-Editor-Expanded-Timeline", from: app)

        timelineSize.tap()
        let compactMode = app.buttons["Compact"]
        XCTAssertTrue(compactMode.waitForExistence(timeout: 5), "The compact timeline mode is unavailable.")
        compactMode.tap()
        XCTAssertTrue(transformAction.waitForExistence(timeout: 5), "Returning to compact mode must preserve layer selection.")

        XCUIDevice.shared.orientation = .landscapeLeft
        let landscapeExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [landscapeExpectation], timeout: 10), .completed)

        assertWorkspaceDoesNotOverlap(
            app: app,
            header: header,
            preview: preview,
            transport: transport,
            timelineHeader: timelineHeader,
            timeline: timeline,
            bottomDock: bottomDock
        )
        assertCompositionCentered(composition, within: preview)
        attachScreenshot(named: "Flow-Editor-Landscape", from: app)
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: identifier)
            .firstMatch
    }

    private func assertWorkspaceDoesNotOverlap(
        app: XCUIApplication,
        header: XCUIElement,
        preview: XCUIElement,
        transport: XCUIElement,
        timelineHeader: XCUIElement,
        timeline: XCUIElement,
        bottomDock: XCUIElement
    ) {
        let windowFrame = app.windows.firstMatch.frame
        for element in [header, preview, transport, timelineHeader, timeline, bottomDock] {
            XCTAssertGreaterThanOrEqual(element.frame.minX, windowFrame.minX - 1, "An editor region extends beyond the left edge of the screen.")
            XCTAssertLessThanOrEqual(element.frame.maxX, windowFrame.maxX + 1, "An editor region extends beyond the right edge of the screen.")
        }
        XCTAssertLessThanOrEqual(header.frame.maxY, preview.frame.minY + 1, "The header overlaps the composition preview.")
        XCTAssertGreaterThan(preview.frame.height, 0, "The composition preview has no usable height.")
        XCTAssertGreaterThanOrEqual(timeline.frame.height, 25, "The timeline does not have enough height to show its ruler.")
        XCTAssertLessThanOrEqual(preview.frame.maxY, transport.frame.minY + 1, "The preview overlaps the transport.")
        XCTAssertLessThanOrEqual(transport.frame.maxY, timelineHeader.frame.minY + 1, "The transport overlaps the timeline header.")
        XCTAssertLessThanOrEqual(timelineHeader.frame.maxY, timeline.frame.minY + 1, "The timeline header overlaps the timeline.")
        XCTAssertLessThanOrEqual(timeline.frame.maxY, bottomDock.frame.minY + 1, "The bottom dock covers timeline rows.")
    }

    private func assertCompositionCentered(_ composition: XCUIElement, within preview: XCUIElement) {
        XCTAssertGreaterThan(composition.frame.width, 0, "The composition has no visible width.")
        XCTAssertGreaterThan(composition.frame.height, 0, "The composition has no visible height.")
        XCTAssertEqual(composition.frame.midX, preview.frame.midX, accuracy: 2, "The composition is not horizontally centred.")
        XCTAssertEqual(composition.frame.midY, preview.frame.midY, accuracy: 2, "The composition is not vertically centred.")
    }

    private func attachScreenshot(named name: String, from app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
