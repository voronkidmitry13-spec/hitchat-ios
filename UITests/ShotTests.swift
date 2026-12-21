import XCTest

/// Launches the app with fixture data (-demo) and saves a screenshot of every main screen to /tmp/hitchat-shots.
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
        sleep(3); shot("1-chats")
        let names = ["friends", "wall", "calls", "settings", "profile"]
        for (i, n) in names.enumerated() {
            let b = app.buttons["tab\(i + 1)"]
            if b.waitForExistence(timeout: 5) { b.tap(); sleep(1); shot("\(i + 2)-\(n)") }
        }
        let t0 = app.buttons["tab0"]
        if t0.waitForExistence(timeout: 5) { t0.tap(); sleep(1) }
        let chat = app.staticTexts["Алиса (прошитая)"]
        if chat.waitForExistence(timeout: 5) { chat.tap(); sleep(2); shot("7-chat") }
    }
}
