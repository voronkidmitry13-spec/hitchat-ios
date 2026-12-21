import XCTest

/// Walks through the main screens with fixture data (-demo) and saves a screenshot of each to /tmp/hitchat-shots.
/// A crash on any of them fails the test.
final class ShotTests: XCTestCase {
    let dir = "/tmp/hitchat-shots"

    private func shot(_ n: String) {
        let s = XCUIScreen.main.screenshot()
        try? s.pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
    }

    override func setUp() {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        addUIInterruptionMonitor(withDescription: "permissions") { alert in
            for t in ["Allow Full Access", "Allow While Using App", "Allow", "OK", "Разрешить"] where alert.buttons[t].exists { alert.buttons[t].tap(); return true }
            return false
        }
    }

    func testScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        func tab(_ i: Int) { let b = app.buttons["tab\(i)"]; XCTAssertTrue(b.waitForExistence(timeout: 8), "tab \(i)"); b.tap(); sleep(1) }

        sleep(3); shot("01-chats")
        app.swipeDown(); sleep(1)
        let story = app.buttons["story-Алиса"]
        if story.waitForExistence(timeout: 5) { story.tap(); sleep(2); shot("02-story"); let x = app.buttons["story-close"]; if x.waitForExistence(timeout: 3) { x.tap(); sleep(1) } }
        let chat = app.staticTexts["Алиса (прошитая)"]
        if chat.waitForExistence(timeout: 5) { chat.tap(); sleep(2); shot("03-chat") }

        // attach panel (gallery, place, poll) and the emoji / sticker panel
        let attach = app.buttons["attach"]
        if attach.waitForExistence(timeout: 5) {
            attach.tap(); sleep(2); shot("04-attach-gallery")
            for t in ["Место", "Опрос"] { let b = app.buttons["atab-\(t)"]; if b.waitForExistence(timeout: 3) { b.tap(); sleep(2); shot("05-attach-\(t)") } }
            let g = app.buttons["atab-Галерея"]
            if g.waitForExistence(timeout: 3) { g.tap(); sleep(3); shot("05-attach-gallery-after") }
            attach.tap(); sleep(1)
        }
        let emoji = app.buttons["emoji-btn"]
        if emoji.waitForExistence(timeout: 5) {
            emoji.tap(); sleep(1); shot("06-emoji")
            let pack = app.buttons["pack-0"]
            if pack.waitForExistence(timeout: 5) { pack.tap(); sleep(1); shot("07-stickers") }
        }
        app.terminate(); app.launch(); sleep(3)

        for (i, n) in ["friends", "wall", "calls"].enumerated() { tab(i + 1); shot("1\(i)-\(n)") }
        tab(4); shot("13-settings")
        let mining = app.buttons["nav-Майнинг"]
        XCTAssertTrue(mining.waitForExistence(timeout: 8), "mining row")
        mining.tap(); sleep(2); shot("14-mining")
        let coin = app.buttons["mine-tap"]
        if coin.waitForExistence(timeout: 5) { for _ in 0..<15 { coin.tap() }; sleep(1) }
        XCTAssertTrue(app.state == .runningForeground, "app is still running after mining taps")
        let backBtn = app.buttons["back"]
        if backBtn.waitForExistence(timeout: 3) { backBtn.tap(); sleep(1) }
        tab(5); sleep(2); shot("15-profile")
    }

    func testProfiles() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        sleep(3)
        // own profile: the avatar tab of the bar
        let me = app.buttons["tab5"]
        XCTAssertTrue(me.waitForExistence(timeout: 8)); me.tap(); sleep(2)
        shot("30-own-profile")
        app.swipeUp(); sleep(1); shot("31-own-profile-down")
        // somebody else's profile: open the chat, tap its header
        app.buttons["tab0"].tap(); sleep(1)
        app.staticTexts["Алиса (прошитая)"].firstMatch.tap(); sleep(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.07)).tap(); sleep(2)
        shot("32-user-profile")
        app.swipeUp(); sleep(1); shot("33-user-profile-down")
        XCTAssertTrue(app.state == .runningForeground)
    }

    func testCallScreen() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-democall"]
        app.launch()
        sleep(3); shot("20-incoming-call")
        XCTAssertTrue(app.state == .runningForeground)
    }
}
