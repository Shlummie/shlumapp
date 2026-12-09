import XCTest

/// Opens and closes every tool from the folder and keeps a screenshot of each screen.
/// CI exports the screenshots as the `ui-screenshots` artifact.
final class ModuleSmokeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testFolderOpensAndClosesEveryTool() {
        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ui-testing-reset"]
        app.launch()

        XCTAssertTrue(app.buttons["tile.remote"].waitForExistence(timeout: 15), "The folder did not appear")
        keepScreenshot(of: app, named: "0-folder")

        for (index, tool) in ["remote", "checklist", "math", "bot"].enumerated() {
            app.buttons["tile.\(tool)"].tap()
            let root = app.descendants(matching: .any)["module.\(tool)"]
            XCTAssertTrue(root.waitForExistence(timeout: 15), "\(tool) did not open")
            keepScreenshot(of: app, named: "\(index + 1)-\(tool)")

            app.buttons["module.home"].firstMatch.tap()
            XCTAssertTrue(app.buttons["tile.\(tool)"].waitForExistence(timeout: 15), "\(tool) did not close")
        }
    }

    @MainActor
    private func keepScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
