import AppKit
import Combine
import Foundation
import SwiftUI
import SpeedControlCore

/// 슬라이더 상한으로 고를 수 있는 값들. 직접 입력은 이 목록 밖의 값도 허용한다.
enum MaxLimitOption: Int, CaseIterable, Identifiable {
    case m1 = 1_000
    case m10 = 10_000
    case m100 = 100_000
    case g1 = 1_000_000
    case g10 = 10_000_000

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .m1: return "1 Mbps"
        case .m10: return "10 Mbps"
        case .m100: return "100 Mbps"
        case .g1: return "1 Gbps"
        case .g10: return "10 Gbps"
        }
    }
}

@MainActor
final class ControlModel: ObservableObject {
    private enum Key {
        static let maxLimit = "maxLimit"
        static let lastDownload = "lastDownload"
        static let lastUpload = "lastUpload"
        static let split = "split"
    }

    /// 상태의 단일 정본은 TrafficLimiter.isEnabled. 뷰는 이 계산 값만 본다.
    var isEnabled: Bool { limiter.isEnabled }
    var isStarting: Bool { limiter.isStarting }
    var isStopping: Bool { limiter.isStopping }
    var hasStaleState: Bool { limiter.hasStaleState }
    var messageText: String? { message ?? limiter.lastError }
    @Published var split: Bool {
        didSet {
            defaults.set(split, forKey: Key.split)
            if !split { set(download, for: .upload) }
        }
    }
    @Published var maxLimit: Int
    @Published var download: Speed
    @Published var upload: Speed
    @Published var downloadText: String
    @Published var uploadText: String
    @Published var maxLimitText: String
    @Published var confirmUninstall = false
    @Published var isCleaningStaleState = false
    @Published var isUninstalling = false
    @Published var message: String?

    private let limiter = TrafficLimiter.shared
    private let defaults = UserDefaults.standard
    private var limiterCancellable: AnyCancellable?

    init() {
        let stored = defaults.integer(forKey: Key.maxLimit)
        let limit = (Speed.minKbps...Speed.hardMaxKbps).contains(stored)
            ? stored : MaxLimitOption.g1.rawValue
        maxLimit = limit
        maxLimitText = String(limit)
        split = defaults.bool(forKey: Key.split)

        let storedDown = defaults.object(forKey: Key.lastDownload) == nil
            ? 100_000 : defaults.integer(forKey: Key.lastDownload)
        let storedUp = defaults.object(forKey: Key.lastUpload) == nil
            ? 100_000 : defaults.integer(forKey: Key.lastUpload)
        let down = Speed.clamp(storedDown, limit: limit)
        let up = Speed.clamp(storedUp, limit: limit)
        download = Speed(kbps: down)
        upload = Speed(kbps: up)
        downloadText = String(down)
        uploadText = String(up)
        // 모든 저장 프로퍼티 초기화 뒤에 헬퍼 상태 구독을 건다.
        limiterCancellable = limiter.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var availablePresets: [Preset] {
        Preset.allCases.filter { $0.speed.kbps <= maxLimit }
    }

    var statusText: String {
        split
            ? "Down \(download.displayText) · Up \(upload.displayText)"
            : "Active \(download.displayText)"
    }

    func maxLimitBinding() -> Binding<Int> {
        Binding(get: { self.maxLimit }, set: { self.setMaxLimit($0) })
    }

    func setMaxLimit(_ value: Int) {
        let next = Speed.clamp(value, limit: Speed.hardMaxKbps)
        maxLimit = next
        maxLimitText = String(next)
        defaults.set(next, forKey: Key.maxLimit)
        set(Speed(kbps: Speed.clamp(download.kbps, limit: next)), for: .download)
        set(Speed(kbps: Speed.clamp(upload.kbps, limit: next)), for: .upload)
    }

    func commitMaxLimitText() {
        guard let value = Int(maxLimitText.trimmingCharacters(in: .whitespacesAndNewlines)),
              (Speed.minKbps...Speed.hardMaxKbps).contains(value) else {
            message = "100 ~ 10,000,000 사이의 숫자를 입력하세요."
            maxLimitText = String(maxLimit)
            return
        }
        message = nil
        setMaxLimit(value)
    }

    func speedBinding(_ direction: Direction) -> Binding<Double> {
        Binding(
            get: { Double(self.value(for: direction).kbps) },
            set: { self.set(Speed(kbps: Int($0)), for: direction) }
        )
    }

    func textBinding(_ direction: Direction) -> Binding<String> {
        Binding(
            get: { self.text(for: direction) },
            set: { self.setText($0, for: direction) }
        )
    }

    func value(for direction: Direction) -> Speed {
        direction == .download ? download : upload
    }

    func text(for direction: Direction) -> String {
        direction == .download ? downloadText : uploadText
    }

    func setText(_ text: String, for direction: Direction) {
        switch direction {
        case .download: downloadText = text
        case .upload: uploadText = text
        }
    }

    func commitText(for direction: Direction) {
        guard let speed = Speed(text: text(for: direction)) else {
            message = "100 ~ 10,000,000 사이의 숫자를 입력하세요."
            return
        }
        if speed.kbps > maxLimit {
            let option = MaxLimitOption.allCases.first { $0.rawValue >= speed.kbps }
            setMaxLimit(option?.rawValue ?? Speed.hardMaxKbps)
        }
        message = nil
        set(speed, for: direction)
    }

    func set(_ speed: Speed, for direction: Direction) {
        let value = Speed(kbps: Speed.clamp(speed.kbps, limit: maxLimit))
        switch direction {
        case .download:
            download = value
            downloadText = String(value.kbps)
            defaults.set(value.kbps, forKey: Key.lastDownload)
            limiter.send(.set(.download, value))
            if !split {
                upload = value
                uploadText = String(value.kbps)
                defaults.set(value.kbps, forKey: Key.lastUpload)
                limiter.send(.set(.upload, value))
            }
        case .upload:
            upload = value
            uploadText = String(value.kbps)
            defaults.set(value.kbps, forKey: Key.lastUpload)
            limiter.send(.set(.upload, value))
        }
    }

    func applyPreset(_ preset: Preset) {
        set(preset.speed, for: .download)
        set(preset.speed, for: .upload)
    }

    func toggle() {
        if isEnabled {
            // 상태는 limiter.stop이 정리 완료 시점에만 내린다.
            limiter.stop()
            return
        }
        message = nil
        limiter.start(download: download, upload: upload) { [weak self] succeeded in
            guard let self else { return }
            if !succeeded { self.message = self.limiter.lastError }
        }
    }

    /// 청소는 사용자가 명시적으로 누른 경우에만 관리자 권한을 요청한다.
    func cleanupStaleState() {
        guard !isCleaningStaleState, !isUninstalling else { return }
        isCleaningStaleState = true
        TrafficLimiter.uninstall(rootOnly: true) { [weak self] succeeded, output in
            guard let self else { return }
            self.isCleaningStaleState = false
            self.limiter.refreshStaleState()
            if !succeeded || self.limiter.hasStaleState {
                self.message = output.isEmpty ? "이전 제한 상태를 정리하지 못했습니다." : output
            } else {
                self.message = nil
            }
        }
    }

    /// 번들 uninstall.sh가 앱 이동까지 담당한다. 성공하면 앱만 종료한다.
    func uninstall() {
        guard !isUninstalling, !isCleaningStaleState else { return }
        isUninstalling = true
        TrafficLimiter.uninstall { [weak self] succeeded, output in
            guard let self else { return }
            if succeeded {
                NSApp.terminate(nil)
            } else {
                self.isUninstalling = false
                self.message = output.isEmpty ? "삭제에 실패했습니다." : output
            }
        }
    }
}
