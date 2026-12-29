import XCTest

final class TransitUITests: XCTestCase {
    @MainActor func testSample() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        func capture(_ title: String) {
            let shot = XCTAttachment(screenshot:app.screenshot())
            shot.name = title
            shot.lifetime = .keepAlways
            add(shot)
        }
        let line = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "38路")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout:10))
        capture("附近")
        line.tap()
        XCTAssertTrue(app.navigationBars["38路"].waitForExistence(timeout:5))
        capture("线路")
        app.buttons["添加收藏"].firstMatch.tap()
        XCTAssertTrue(app.buttons["取消收藏"].firstMatch.waitForExistence(timeout:5))
        app.buttons["换向"].firstMatch.tap()
        XCTAssertTrue(app.buttons["添加收藏"].firstMatch.waitForExistence(timeout:5))
        app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "首站发车时间")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["06:00"].waitForExistence(timeout:5))
        capture("班次")
        app.terminate()
        app.launch()
        app.tabBars.buttons["收藏"].tap()
        XCTAssertTrue(line.waitForExistence(timeout:5))
        capture("收藏")
    }
}
