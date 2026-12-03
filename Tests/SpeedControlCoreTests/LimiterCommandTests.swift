import XCTest
@testable import SpeedControlCore

final class LimiterCommandTests: XCTestCase {
    func testWireRoundTrip() {
        let commands: [LimiterCommand] = [
            .set(.download, Speed(kbps: 512)),
            .set(.upload, Speed(kbps: 1_000_000)),
            .exit
        ]
        for command in commands {
            XCTAssertEqual(LimiterCommand(wireText: command.wireText), command)
        }
    }

    func testAcceptsOneLineWithTrailingNewline() {
        XCTAssertEqual(LimiterCommand(wireText: "UP 4096\n"), .set(.upload, Speed(kbps: 4096)))
    }

    func testRejectsAnythingOutsideTheProtocol() {
        for text in ["", "EXIT 1", "DOWN", "DOWN 99", "DOWN 10000001", "DOWN -1", "DOWN abc", "DROP 1000", "DOWN 1000 EXTRA", "DOWN 1000; rm -rf /"] {
            XCTAssertNil(LimiterCommand(wireText: text), "must reject: \(text)")
        }
    }
}
