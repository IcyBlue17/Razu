import XCTest

/// Launches the app in demo mode on each main screen, in dark and light, so CI can publish
/// screenshots for design review without anyone running Xcode.
final class ScreenshotTests: XCTestCase {
    private static let screens = [
        "home", "welcome", "library", "playlist", "search-empty", "search", "settings", "netease",
        "nowplaying", "nowplaying-lyrics", "nowplaying-queue",
    ]

    @MainActor
    func testCaptureScreens() {
        for appearance in ["dark", "light"] {
            for screen in Self.screens {
                capture(screen: screen, appearance: appearance)
            }
        }
    }

    @MainActor
    private func capture(screen: String, appearance: String) {
        let app = XCUIApplication()
        app.launchArguments = ["-RazuDemo", "YES", "-RazuAppearance", appearance]
        if screen == "welcome" {
            app.launchArguments += ["-RazuDemoEmpty", "YES"]
        } else if screen != "home" {
            app.launchArguments += ["-RazuScreen", screen]
        }
        app.launch()
        // Covers are drawn locally; give seeding, navigation and cross-fades time to settle.
        _ = app.wait(for: .runningForeground, timeout: 10)
        Thread.sleep(forTimeInterval: 3)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(screen)-\(appearance)"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
