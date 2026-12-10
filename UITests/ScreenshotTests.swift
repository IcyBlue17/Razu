import XCTest

/// Launches the app and captures each tab, so CI can publish screenshots without anyone running Xcode.
final class ScreenshotTests: XCTestCase {
    @MainActor
    func testCaptureTabs() {
        let app = XCUIApplication()
        app.launch()

        for tab in ["资料库", "正在播放", "来源"] {
            let button = app.tabBars.buttons[tab]
            if button.waitForExistence(timeout: 5) {
                button.tap()
            }
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = tab
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
