import Foundation
import SwiftUI

/// 앱 전체 색상의 단일 정본. 다른 파일은 이 상수만 참조한다.
enum Theme {
    static let active = Color(hex: "#14B8A6")          // ON·활성 상태 (teal)
    static let download = Color(hex: "#6366F1")        // 다운로드 (indigo)
    static let upload = Color(hex: "#F59E0B")          // 업로드 (amber)
    static let presetSelected = Color(hex: "#6366F1")  // 선택된 프리셋 (indigo)
    static let error = Color(hex: "#F43F5E")           // 오류 메시지 (rose)
    static let secondary: Color = .secondary           // 시스템 기본 보조 색
}

/// 16진수 색상 확장은 이 파일에만 둔다.
extension Color {
    init(hex: String) {
        let digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var number: UInt64 = 0
        Scanner(string: digits).scanHexInt64(&number)
        let red = Double((number >> 16) & 0xFF) / 255
        let green = Double((number >> 8) & 0xFF) / 255
        let blue = Double(number & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}
