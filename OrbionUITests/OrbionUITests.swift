import XCTest

final class OrbionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchFreshApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing",
            "-ApplePersistenceIgnoreState", "YES",
            "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 1) {
            app.menuBars.menuBarItems["File"].click()
            app.menuItems["New Window"].click()
        }
        return app
    }

    private func launchAppWithChartFixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-ui-testing",
            "-ui-test-seed-charts",
            "-ApplePersistenceIgnoreState", "YES",
            "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        app.activate()
        if !app.windows.firstMatch.waitForExistence(timeout: 1) {
            app.menuBars.menuBarItems["File"].click()
            app.menuItems["New Window"].click()
        }
        return app
    }

    private func completeOnboarding(in app: XCUIApplication) {
        XCTAssertTrue(app.buttons["onboarding.getStarted"].waitForExistence(timeout: 3))
        app.buttons["onboarding.getStarted"].click()
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForExistence(timeout: 2))
        app.buttons["onboarding.continue"].click()
        XCTAssertTrue(app.buttons["onboarding.skipApp"].waitForExistence(timeout: 2))
        app.buttons["onboarding.skipApp"].click()
        XCTAssertTrue(app.buttons["onboarding.openApp"].waitForExistence(timeout: 2))
        app.buttons["onboarding.openApp"].click()
    }

    @MainActor
    func testOnboardingCanReachTheMainAppWithoutNetworkAccess() throws {
        let app = launchFreshApp()
        XCTAssertTrue(app.staticTexts["onboarding.welcome"].waitForExistence(timeout: 3))

        app.buttons["onboarding.getStarted"].click()
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForExistence(timeout: 2))
        app.buttons["onboarding.continue"].click()
        XCTAssertTrue(app.buttons["onboarding.skipApp"].waitForExistence(timeout: 2))
        app.buttons["onboarding.skipApp"].click()
        XCTAssertTrue(app.buttons["onboarding.openApp"].waitForExistence(timeout: 2))
        app.buttons["onboarding.openApp"].click()

        XCTAssertTrue(app.staticTexts["Dashboard"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Subscribe"].exists)
    }

    @MainActor
    func testExpiredLegacyTrialCanOpenResearch() throws {
        let app = launchAppWithChartFixture()
        XCTAssertTrue(app.staticTexts["Chart Test App 1"].waitForExistence(timeout: 3))
        app.staticTexts["Research"].firstMatch.click()
        XCTAssertTrue(app.buttons["Analyze"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Subscribe"].exists)
        XCTAssertFalse(app.buttons["Restore Purchases"].exists)
    }

    @MainActor
    func testAddAppKeepsNetworkActionDisabledUntilInputExists() throws {
        let app = launchFreshApp()
        app.buttons["onboarding.getStarted"].click()
        app.buttons["onboarding.continue"].click()

        XCTAssertTrue(app.buttons["Add App"].waitForExistence(timeout: 2))
        app.buttons["Add App"].click()
        XCTAssertTrue(app.textFields["addApp.input"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["addApp.lookup"].isEnabled)

        app.textFields["addApp.input"].click()
        app.textFields["addApp.input"].typeText("not-an-app-store-id")
        XCTAssertTrue(app.buttons["addApp.lookup"].isEnabled)
        XCTAssertFalse(app.buttons["addApp.commit"].isEnabled)
    }

    @MainActor
    func testAppleChartsShowsOfficialSourceDisclosure() throws {
        let app = launchFreshApp()
        completeOnboarding(in: app)

        XCTAssertTrue(app.staticTexts["sidebar.charts"].waitForExistence(timeout: 3))
        app.staticTexts["sidebar.charts"].click()

        XCTAssertTrue(app.staticTexts["charts.provenance.title"].waitForExistence(timeout: 3))
        let detail = app.staticTexts["charts.provenance.detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["charts.refresh"].exists)
    }

    @MainActor
    func testAppleChartsKeepsControlsAboveRowsWhenWindowIsMaximized() throws {
        let app = launchAppWithChartFixture()
        XCTAssertTrue(app.staticTexts["sidebar.charts"].waitForExistence(timeout: 3))
        app.staticTexts["sidebar.charts"].click()

        let title = app.staticTexts["charts.provenance.title"]
        let detail = app.staticTexts["charts.provenance.detail"]
        let firstPosition = app.staticTexts["charts.position.1"]
        let refresh = app.buttons["charts.refresh"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        XCTAssertTrue(detail.waitForExistence(timeout: 2))
        XCTAssertTrue(firstPosition.waitForExistence(timeout: 2))
        XCTAssertTrue(refresh.exists)

        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).doubleClick()
        XCTAssertTrue(firstPosition.waitForExistence(timeout: 3))

        XCTAssertGreaterThan(firstPosition.frame.minY, detail.frame.maxY)
        XCTAssertGreaterThan(refresh.frame.minY, window.frame.minY)
        XCTAssertLessThan(refresh.frame.maxY, title.frame.minY)
    }

    @MainActor
    func testAppleChartsHighlightsTrackedAppAndOpensSavedHistory() throws {
        let app = launchAppWithChartFixture()
        XCTAssertTrue(app.staticTexts["sidebar.charts"].waitForExistence(timeout: 3))
        app.staticTexts["sidebar.charts"].click()

        let tracked = app.descendants(matching: .any)["charts.tracked.10001"]
        XCTAssertTrue(tracked.waitForExistence(timeout: 3))

        let history = app.descendants(matching: .any)["charts.history.10001"]
        XCTAssertTrue(history.waitForExistence(timeout: 2))
        history.click()

        XCTAssertTrue(app.staticTexts["Best observed"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Appearances"].exists)
        XCTAssertTrue(app.buttons["Done"].exists)
    }

    @MainActor
    func testAppleChartsExportPresentsNativeSaveSheetWithoutCrashing() throws {
        let app = launchAppWithChartFixture()
        XCTAssertTrue(app.staticTexts["sidebar.charts"].waitForExistence(timeout: 3))
        app.staticTexts["sidebar.charts"].click()

        let export = app.buttons["charts.export"]
        XCTAssertTrue(export.waitForExistence(timeout: 3))
        export.click()

        let cancel = app.sheets["save-panel"].buttons["CancelButton"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        XCTAssertEqual(app.state, .runningForeground)
        cancel.click()
        XCTAssertTrue(app.staticTexts["charts.provenance.title"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments = [
                "-ui-testing",
                "-ApplePersistenceIgnoreState", "YES",
                "-NSQuitAlwaysKeepsWindows", "NO"
            ]
            app.launch()
        }
    }
}
