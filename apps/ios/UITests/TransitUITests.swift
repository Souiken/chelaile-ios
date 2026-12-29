import XCTest

final class TransitUITests: XCTestCase {
    @MainActor func testSample() {
        let app = XCUIApplication()
        app.launchArguments = ["-TransitDemo","-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        func capture(_ title: String) {
            let shot = XCTAttachment(screenshot:app.screenshot())
            shot.name = title
            shot.lifetime = .keepAlways
            add(shot)
        }
        // Demo 38路 toward 海光寺, boarding at 解放桥 (stop 2).
        continueAfterFailure = false
        let tripID = "demo:sample-0-0:0:2:"
        let line = app.buttons["nearby." + tripID]
        XCTAssertTrue(line.waitForExistence(timeout:10))
        capture("附近")
        line.tap()
        XCTAssertTrue(app.navigationBars["38路"].waitForExistence(timeout:5))
        capture("线路")
        let addFavorite = app.buttons["添加收藏"].firstMatch
        let removeFavorite = app.buttons["取消收藏"].firstMatch
        if removeFavorite.exists {
            removeFavorite.tap()
        }
        XCTAssertTrue(addFavorite.waitForExistence(timeout:5))
        addFavorite.tap()
        XCTAssertTrue(app.buttons["取消收藏"].firstMatch.waitForExistence(timeout:5))
        app.buttons["换向"].firstMatch.tap()
        XCTAssertTrue(app.buttons["添加收藏"].firstMatch.waitForExistence(timeout:5))
        app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "首站发车时间")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["06:00"].waitForExistence(timeout:5))
        capture("班次")
        app.terminate()
        app.launch()
        let tab = app.tabBars.buttons["收藏"]
        XCTAssertTrue(tab.waitForExistence(timeout:10))
        tab.tap()
        let favorite = app.buttons["favorite." + tripID]
        XCTAssertTrue(favorite.waitForExistence(timeout:10), "重启后未找到解放桥站开往海光寺的 38 路收藏")
        capture("收藏")
        favorite.tap()
        XCTAssertTrue(app.buttons["取消收藏"].firstMatch.waitForExistence(timeout:5))
    }
}
