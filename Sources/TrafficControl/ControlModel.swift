import Foundation
import SwiftUI
import SpeedControlCore

@MainActor
final class ControlModel: ObservableObject {
    @Published var isEnabled = false
    @Published var split = false
    @Published var download = Speed(kbps: 100_000)
    @Published var upload = Speed(kbps: 100_000)
    @Published var downloadText = "100000"
    @Published var uploadText = "100000"
    @Published var message: String?

    private let limiter = TrafficLimiter.shared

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
            message = "100 ~ 1,000,000 사이의 숫자를 입력하세요."
            return
        }
        message = nil
        set(speed, for: direction)
    }

    func set(_ speed: Speed, for direction: Direction) {
        switch direction {
        case .download:
            download = speed
            downloadText = String(speed.kbps)
            limiter.send(.set(.download, speed))
        case .upload:
            upload = speed
            uploadText = String(speed.kbps)
            limiter.send(.set(.upload, speed))
        }
    }

    func applyPreset(_ preset: Preset) {
        set(preset.speed, for: .download)
        set(preset.speed, for: .upload)
    }

    func toggle() {
        if isEnabled {
            limiter.stop { [weak self] in self?.isEnabled = false }
            return
        }
        message = nil
        limiter.start(download: download, upload: upload) { [weak self] succeeded in
            guard let self else { return }
            self.isEnabled = succeeded
            if !succeeded { self.message = self.limiter.lastError }
        }
    }
}
