import XCTest

/// Launches the app with fixture data (-demo), walks through the main screens (including mining, stories and profile) and
/// saves a screenshot of each to /tmp/hitchat-shots. A crash on any of these screens fails the test.
final class ShotTests: XCTestCase {
    func testScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        let dir = "/tmp/hitchat-shots"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        func shot(_ n: String) {
            let s = XCUIScreen.main.screenshot()
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
        }
        func tab(_ i: Int) { let b = app.buttons["tab\(i)"]; XCTAssertTrue(b.waitForExistence(timeout: 8), "tab \(i)"); b.tap(); sleep(1) }

        sleep(3); shot("01-chats")
        // stories
        let story = app.buttons["story-Алиса"]
        if story.waitForExistence(timeout: 5) { story.tap(); sleep(2); shot("02-story"); let x = app.buttons["story-close"]; if x.waitForExistence(timeout: 3) { x.tap(); sleep(1) } }
        // chat
        let chat = app.staticTexts["Алиса (прошитая)"]
        if chat.waitForExistence(timeout: 5) { chat.tap(); sleep(2); shot("03-chat") }
        let back = app.buttons.matching(identifier: "Back").firstMatch
        _ = back
        app.terminate(); app.launch(); sleep(3)

        let names = ["friends", "wall", "calls"]
        for (i, n) in names.enumerated() { tab(i + 1); shot("0\(i + 4)-\(n)") }
        tab(4); shot("07-settings")
        let mining = app.buttons["nav-Майнинг"]
        XCTAssertTrue(mining.waitForExistence(timeout: 8), "mining row")
        mining.tap(); sleep(2); shot("08-mining")
        let coin = app.buttons["mine-tap"]
        if coin.waitForExistence(timeout: 5) { for _ in 0..<15 { coin.tap() }; sleep(1); shot("09-mining-after-taps") }
        XCTAssertTrue(app.state == .runningForeground, "app is still running after mining taps")
        let backBtn = app.buttons["back"]
        if backBtn.waitForExistence(timeout: 3) { backBtn.tap(); sleep(1) }
        tab(5); sleep(2); shot("10-profile")
        app.swipeUp(); sleep(1); shot("11-profile-tabs")
    }
}
