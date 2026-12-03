import XCTest
@testable import SpeedControlCore

final class SpeedTests: XCTestCase {
    func testClampsOutOfRangeValues() {
        XCTAssertEqual(Speed(kbps: 1).kbps, 100)
        XCTAssertEqual(Speed(kbps: 20_000_000).kbps, Speed.hardMaxKbps)
    }

    func testHardMaximumIsTenGbps() {
        XCTAssertEqual(Speed.hardMaxKbps, 10_000_000)
        XCTAssertEqual(Speed(text: "10000000")?.kbps, 10_000_000)
        XCTAssertNil(Speed(text: "10000001"))
    }

    func testClampHonoursSelectedLimit() {
        XCTAssertEqual(Speed.clamp(2_000_000, limit: 1_000_000), 1_000_000)
        XCTAssertEqual(Speed.clamp(5_000, limit: 10_000), 5_000)
        XCTAssertEqual(Speed.clamp(5_000, limit: 1_000), 1_000)
        XCTAssertEqual(Speed.clamp(50, limit: 1_000), 100)
        XCTAssertEqual(Speed.clamp(20_000_000, limit: 10_000_000), 10_000_000)
    }

    func testTextInputAcceptsOnlyInRangeIntegers() {
        XCTAssertEqual(Speed(text: "1500")?.kbps, 1500)
        XCTAssertEqual(Speed(text: "  512  ")?.kbps, 512)
        XCTAssertNil(Speed(text: "99"))
        XCTAssertNil(Speed(text: "10000001"))
        XCTAssertNil(Speed(text: "1.5"))
        XCTAssertNil(Speed(text: "abc"))
        XCTAssertNil(Speed(text: ""))
    }

    /// 기존 구현은 1500 → 1Mbit/s로 반올림됐다. 항상 정확한 Kbit/s를 써야 한다.
    func testDnctlValueKeepsExactNumber() {
        XCTAssertEqual(Speed(kbps: 1500).dnctlValue, "1500Kbit/s")
        XCTAssertEqual(Speed(kbps: 999_999).dnctlValue, "999999Kbit/s")
        XCTAssertEqual(Speed(kbps: 10_000_000).dnctlValue, "10000000Kbit/s")
    }

    func testDisplayTextUsesExpectedUnits() {
        XCTAssertEqual(Speed(kbps: 512).displayText, "512 Kbps")
        XCTAssertEqual(Speed(kbps: 1500).displayText, "1.5 Mbps")
        XCTAssertEqual(Speed(kbps: 1_000_000).displayText, "1.00 Gbps")
        XCTAssertEqual(Speed(kbps: 10_000_000).displayText, "10.00 Gbps")
    }

    func testPresetsAreWithinSupportedRange() {
        for preset in Preset.allCases {
            XCTAssertEqual(preset.speed.kbps, preset.rawValue)
            XCTAssertLessThanOrEqual(preset.rawValue, Speed.hardMaxKbps)
        }
    }
}
