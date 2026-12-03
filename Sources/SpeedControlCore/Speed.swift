import Foundation

public enum Direction: String, Sendable {
    case download
    case upload
}

/// 검증된 대역폭 값. 단위는 Kbit/s.
public struct Speed: Equatable, Sendable {
    public static let minKbps = 100
    /// 헬퍼가 받아들일 수 있는 절대 상한(10 Gbps). 설정으로 바꾸는 상한과 별개다.
    public static let hardMaxKbps = 10_000_000
    /// 이전 버전과 호환되는 기본 상한(1 Gbps).
    public static let maxKbps = 1_000_000

    public let kbps: Int

    /// 범위를 벗어난 값은 경계값으로 보정한다. UI 슬라이더처럼 항상 유효한 값이 필요한 곳에서 쓴다.
    public init(kbps: Int) {
        self.kbps = Self.clamp(kbps)
    }

    /// 사용자 입력용. 숫자가 아니거나 절대 범위 밖이면 nil.
    public init?(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed),
              value >= Self.minKbps, value <= Self.hardMaxKbps else { return nil }
        self.kbps = value
    }

    /// 절대 상한 기준 보정.
    public static func clamp(_ value: Int) -> Int {
        min(max(value, minKbps), hardMaxKbps)
    }

    /// 사용자가 고른 "최대 속도" 설정을 반영한 보정. 상한을 낮출 때 현재값을 함께 내린다.
    public static func clamp(_ value: Int, limit: Int) -> Int {
        let upper = min(max(limit, minKbps), hardMaxKbps)
        return min(max(value, minKbps), upper)
    }

    /// dnctl에는 항상 Kbit/s 한 단위로 넘긴다. 정수 나눗셈으로 반올림되는 값이 없게 한다.
    public var dnctlValue: String { "\(kbps)Kbit/s" }

    /// UI와 로그가 함께 쓰는 유일한 표시 포맷.
    public var displayText: String {
        if kbps >= 1_000_000 {
            return String(format: "%.2f Gbps", Double(kbps) / 1_000_000)
        }
        if kbps >= 1_000 { return String(format: "%.1f Mbps", Double(kbps) / 1_000) }
        return "\(kbps) Kbps"
    }
}

public enum Preset: Int, CaseIterable, Sendable {
    case k512 = 512
    case m1 = 1_000
    case m10 = 10_000
    case m100 = 100_000
    case m500 = 500_000
    case g1 = 1_000_000

    public var label: String {
        switch self {
        case .k512: return "512K"
        case .m1: return "1M"
        case .m10: return "10M"
        case .m100: return "100M"
        case .m500: return "500M"
        case .g1: return "1G"
        }
    }

    public var speed: Speed { Speed(kbps: rawValue) }
}
