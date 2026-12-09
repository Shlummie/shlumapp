import XCTest

/// Walks the main screens of every tool and keeps a screenshot of each, so the whole app can be
/// reviewed from CI (`ui-screenshots` artifact). Fails when a screen does not open or close.
final class ScreenTourUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testMainScreensOfEveryToolOpen() {
        app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["tile.remote"].waitForExistence(timeout: 15), "The folder did not appear")

        openTool("remote")
        tap(app.buttons["remote.tab.macros"])
        keep("remote-macros")
        tap(app.buttons["Settings"].firstMatch)
        keep("remote-settings")
        tap(app.buttons["Done"].firstMatch)
        closeTool("remote")

        openTool("checklist")
        keep("checklist-today")
        tap(app.buttons["checklist.all"])
        XCTAssertTrue(app.navigationBars["All tasks"].waitForExistence(timeout: 15), "All tasks did not open")
        keep("checklist-all")
        tap(app.navigationBars["All tasks"].buttons.element(boundBy: 0))
        XCTAssertTrue(app.buttons["checklist.all"].waitForExistence(timeout: 15), "All tasks did not go back")
        tap(app.buttons["checklist.new"])
        keep("checklist-editor")
        tap(app.buttons["Cancel"].firstMatch)
        tap(app.buttons["checklist.settings"])
        keep("checklist-settings")
        tap(app.buttons["Done"].firstMatch)
        closeTool("checklist")

        openTool("math")
        for tab in ["Practice", "Progress", "Techniques", "Settings"] {
            tap(app.tabBars.buttons[tab])
            keep("math-\(tab.lowercased())")
        }
        tap(app.tabBars.buttons["Home"])
        tap(app.buttons["math.home.daily"])
        XCTAssertTrue(app.descendants(matching: .any)["math.session.problem"].waitForExistence(timeout: 15))
        keep("math-session")
        if app.buttons["math.pad.1"].exists {
            tap(app.buttons["math.pad.1"])
            tap(app.buttons["math.pad.enter"])
            keep("math-session-feedback")
        }
        tap(app.buttons["math.session.pause"])
        tap(app.buttons["math.session.leave"])
        closeTool("math")

        openTool("bot")
        tap(app.buttons["Add address"])
        keep("bot-address")
        tap(app.buttons["Cancel"].firstMatch)
        closeTool("bot")
    }

    @MainActor
    private func openTool(_ tool: String) {
        tap(app.buttons["tile.\(tool)"])
        XCTAssertTrue(app.descendants(matching: .any)["module.\(tool)"].waitForExistence(timeout: 15), "\(tool) did not open")
    }

    @MainActor
    private func closeTool(_ tool: String) {
        tap(app.buttons["module.home"].firstMatch)
        XCTAssertTrue(app.buttons["tile.\(tool)"].waitForExistence(timeout: 15), "\(tool) did not close")
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "Missing \(element)", file: file, line: line)
        element.tap()
    }

    @MainActor
    private func keep(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
