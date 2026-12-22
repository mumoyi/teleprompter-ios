import XCTest

final class AppUITests: XCTestCase {
    @MainActor
    func testCreateScriptAndEmptyValidation() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        app.buttons["new-script"].tap()
        XCTAssertFalse(app.buttons["record-script"].isEnabled)
        let title = app.textFields["script-title"]
        title.tap()
        title.typeText("Test script")
        let body = app.textViews["script-body"]
        body.tap()
        body.typeText("Hello, this is a script.")
        app.buttons["save-script"].tap()
        XCTAssertTrue(app.staticTexts["Test script"].waitForExistence(timeout: 3))
        screenshot("home", app: app)
        app.buttons["拍摄"].tap()
        checkCaptureControls(app)
    }

    @MainActor
    func testSettingsAndAIInputDoNotRequireCamera() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        app.buttons["settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["capture-quality"].exists)
        XCTAssertFalse(app.textFields["backend-url"].exists)
        XCTAssertFalse(app.secureTextFields["backend-access-code"].exists)
        screenshot("settings", app: app)
        app.buttons["settings-done"].tap()
        app.buttons["ai-writing"].tap()
        XCTAssertTrue(app.textViews["writing-input"].exists)
        XCTAssertFalse(app.buttons["generate-writing"].isEnabled)
        XCTAssertFalse(app.buttons["服务设置"].exists)
        screenshot("writing", app: app)
    }

    @MainActor
    func testFourQualityOptionsAndSavedSelection() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        app.buttons["settings"].tap()
        app.buttons["capture-quality"].tap()
        for title in ["4K / 30 帧", "4K / 60 帧", "1080p / 30 帧", "1080p / 60 帧"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3))
        }
        app.buttons["4K / 60 帧"].tap()
        screenshot("settings-60fps", app: app)
        app.buttons["settings-done"].tap()
        app.terminate()
        app.launch()
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["capture-quality"].label.contains("4K / 60 帧"))
    }

    @MainActor
    func testCameraQualityAndZoomOnDevice() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("镜头与倍率界面需要真实相机")
        #else
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing"]
        app.launch()
        app.buttons["new-script"].tap()
        app.textViews["script-body"].tap()
        app.textViews["script-body"].typeText("Camera controls preview test.")
        app.buttons["收起键盘"].tap()
        app.buttons["record-script"].tap()
        let quality = app.buttons["recording-quality"]
        XCTAssertTrue(quality.waitForExistence(timeout: 10))
        XCTAssertTrue(quality.isEnabled)
        quality.tap()
        app.buttons["recording-quality-picker"].tap()
        app.buttons["4K / 60 帧"].tap()
        XCTAssertTrue(app.sliders["camera-zoom"].exists)
        app.sliders["camera-zoom"].adjust(toNormalizedSliderPosition: 0.5)
        app.buttons["完成"].tap()
        XCTAssertEqual(quality.value as? String, "4K / 60 帧")
        app.buttons["切换镜头"].tap()
        let ultraWide = app.buttons["倍率 0.5×"]
        XCTAssertTrue(ultraWide.waitForExistence(timeout: 10))
        ultraWide.tap()
        app.buttons["倍率 5×"].tap()
        XCTAssertTrue(app.buttons["开始录制"].isEnabled)
        quality.tap()
        app.buttons["recording-quality-picker"].tap()
        app.buttons["1080p / 60 帧"].tap()
        app.buttons["完成"].tap()
        XCTAssertEqual(quality.value as? String, "1080p / 60 帧")
        app.buttons["切换镜头"].tap()
        XCTAssertTrue(app.buttons["倍率 1×"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["倍率 0.5×"].exists)
        app.buttons["关闭拍摄"].tap()
        #endif
    }

    @MainActor
    func testLargeTextEditorAndCaptureControls() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.buttons["new-script"].tap()
        let body = app.textViews["script-body"]
        body.tap()
        body.typeText("A short script for a layout check.")
        screenshot("editor-large-keyboard", app: app)
        app.buttons["收起键盘"].tap()
        XCTAssertTrue(app.buttons["record-script"].isHittable)
        screenshot("editor-large", app: app)
        app.buttons["record-script"].tap()
        checkCaptureControls(app, suffix: "-large")
    }

    @MainActor
    private func checkCaptureControls(_ app: XCUIApplication, suffix: String = "") {
        // The simulator may request audio access, then report that no camera exists.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<2 {
            if springboard.alerts.firstMatch.waitForExistence(timeout: 2) {
                let allow = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["允许", "好", "OK", "Allow"])).firstMatch
                if allow.exists { allow.tap() }
            }
        }
        XCTAssertTrue(app.buttons["隐藏台词"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["提词设置"].isHittable)
        screenshot("recording-simulator" + suffix, app: app)
        app.buttons["隐藏台词"].tap()
        XCTAssertTrue(app.buttons["显示台词"].exists)
        app.buttons["显示台词"].tap()
        app.buttons["提词设置"].tap()
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 3))
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["关闭拍摄"].isHittable)
        app.buttons["关闭拍摄"].tap()
    }

    @MainActor
    private func screenshot(_ name: String, app: XCUIApplication) {
        // Element existence can precede the end of a sheet transition.
        Thread.sleep(forTimeInterval: 1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
