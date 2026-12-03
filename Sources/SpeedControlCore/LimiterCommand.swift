import Foundation

/// 앱 → 권한 헬퍼로 보내는 유일한 명령 집합. 문자열은 숫자와 고정 키워드만 허용한다.
public enum LimiterCommand: Equatable, Sendable {
    case set(Direction, Speed)
    case exit

    public var wireText: String {
        switch self {
        case .set(.download, let speed): return "DOWN \(speed.kbps)\n"
        case .set(.upload, let speed): return "UP \(speed.kbps)\n"
        case .exit: return "EXIT\n"
        }
    }

    public init?(wireText: String) {
        let tokens = wireText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)

        switch (tokens.first, tokens.count) {
        case ("EXIT"?, 1):
            self = .exit
        case ("DOWN"?, 2), ("UP"?, 2):
            guard let value = Int(tokens[1]), let speed = Speed(text: String(value)) else { return nil }
            self = .set(tokens[0] == "DOWN" ? .download : .upload, speed)
        default:
            return nil
        }
    }
}
