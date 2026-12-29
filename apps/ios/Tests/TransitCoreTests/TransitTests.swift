import XCTest
@testable import TransitCore

final class TransitTests: XCTestCase {
    func testEnvelope() throws {
        let body = try Record.unpack(Data(#"**YGKJ{"jsonr":{"status":"00","data":{"cityId":"001"}}}YGKJ##"#.utf8))
        XCTAssertEqual(body.text("cityId"), "001")
        XCTAssertEqual(try Record.unpack(Data(#"{"data":{"n":12}}"#.utf8)).number("n"),12)
        let blank = try Record.unpack(Data(#"{"jsonr":{"status":"01"}}"#.utf8))
        XCTAssertTrue(try blank.list("lines",Line.read).isEmpty)
        for value in ["<html>", "{", #"{"jsonr":{"status":"12009"}}"#, #"{"data":{"encryptResult":"x"}}"#] {
            XCTAssertThrowsError(try Record.unpack(Data(value.utf8)))
        }
        XCTAssertThrowsError(try Record(["lines":[[:]]]).list("lines",Line.read))
    }
    func testETA() {
        func eta(_ state: [String:Any]) -> String {
            Record(["stnStates":[state]]).prediction(now:Date(timeIntervalSince1970:100))
        }
        XCTAssertEqual(eta(["value":3,"seconds":"61"]), "3 站 · 2 分钟")
        XCTAssertEqual(eta(["value":3,"time":0,"seconds":61]), "3 站 · 即将到站")
        XCTAssertEqual(eta(["arrivalTime":99000]), "暂无实时信息")
        XCTAssertEqual(eta(["arrivalTime":161000]), "2 分钟")
    }
    func testSearchAndDirection() {
        let lines = ["138","38快","38路","38"].enumerated().map {
            Line(code:String($0.offset),name:$0.element,from:"A",to:"B",direction:0)
        }
        XCTAssertEqual(Line.search("３８路",in:lines).map(\.name),["38路","38","38快","138"])
        let reverse = Line(code:"r",name:"38",from:"B",to:"A",direction:1)
        XCTAssertEqual(lines[3].reverse(in:lines + [reverse]),[reverse])
    }
    func testOrder() {
        let stops = [5,7,8,9].map { Stop(id:$0,name:String($0)) }
        let route = Route(stops:stops,info:[])
        XCTAssertEqual(route.arrival([9,5,7],at:stops[2]),"还有 1 站")
        XCTAssertEqual(route.arrival([5],at:stops[2]),"还有 2 站")
        XCTAssertEqual(route.arrival([9],at:stops[2]),"等待下一班")
        XCTAssertNil(Stop(id:3,name:"5").match(in:stops + [Stop(id:10,name:"5")]))
    }
}
