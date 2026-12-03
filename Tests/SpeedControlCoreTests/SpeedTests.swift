import XCTest
@testable import SpeedControlCore

final class SpeedTests: XCTestCase {
    func testClampsOutOfRangeValues() {
        XCTAssertEqual(Speed(kbps: 1).kbps, 100)
        XCTAssertEqual(Speed(kbps: 2_000_000).kbps, 1_000_000)
    }

    func testTextInputAcceptsOnlyInRangeIntegers() {
        XCTAssertEqual(Speed(text: "1500")?.kbps, 1500)
        XCTAssertEqual(Speed(text: "  512  ")?.kbps, 512)
        XCTAssertNil(Speed(text: "99"))
        XCTAssertNil(Speed(text: "1000001"))
        XCTAssertNil(Speed(text: "1.5"))
        XCTAssertNil(Speed(text: "abc"))
        XCTAssertNil(Speed(text: ""))
    }

    /// 기존 구현은 1500 → 1Mbit/s로 반올림됐다. 항상 정확한 Kbit/s를 써야 한다.
    func testDnctlValueKeepsExactNumber() {
        XCTAssertEqual(Speed(kbps: 1500).dnctlValue, "1500Kbit/s")
        XCTAssertEqual(Speed(kbps: 999_999).dnctlValue, "999999Kbit/s")
        XCTAssertEqual(Speed(kbps: 1_000_000).dnctlValue, "1000000Kbit/s")
    }

    func testDisplayTextUsesExpectedUnits() {
        XCTAssertEqual(Speed(kbps: 512).displayText, "512 Kbps")
        XCTAssertEqual(Speed(kbps: 1500).displayText, "1.5 Mbps")
        XCTAssertEqual(Speed(kbps: 1_000_000).displayText, "1.00 Gbps")
    }

    func testPresetsAreWithinSupportedRange() {
        for preset in Preset.allCases {
            XCTAssertEqual(preset.speed.kbps, preset.rawValue)
        }
    }
}
