import SwiftUI
import SpeedControlCore

struct ContentView: View {
    @StateObject private var model = ControlModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Toggle(isOn: Binding(get: { model.isEnabled }, set: { _ in model.toggle() })) {
                    Text(model.isEnabled ? "ON" : "OFF")
                        .font(.headline)
                        .foregroundStyle(model.isEnabled ? Theme.active : Theme.secondary)
                }
                .toggleStyle(.switch)
                .disabled(model.isStarting || model.isStopping)
                Spacer()
                Toggle("Split Up/Down", isOn: $model.split)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if model.isEnabled {
                Label(model.statusText, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.active)
            }

            if model.hasStaleState {
                VStack(alignment: .leading, spacing: 6) {
                    Text("이전 제한 상태가 남아 있을 수 있습니다.")
                        .font(.caption)
                        .foregroundStyle(Theme.error)
                    Button("이전 제한 정리…") { model.cleanupStaleState() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(model.isCleaningStaleState || model.isUninstalling)
                }
            }

            Divider()

            speedSection(.download)
            if model.split { speedSection(.upload) }

            if !model.split {
                Text("Presets").font(.caption).foregroundStyle(Theme.secondary)
                HStack(spacing: 6) {
                    ForEach(model.availablePresets, id: \.self) { preset in
                        Button(preset.label) { model.applyPreset(preset) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(model.download == preset.speed ? Theme.presetSelected : Theme.secondary)
                    }
                }
            }

            Divider()

            HStack {
                Text("최대 속도").font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                TextField("Kbps", text: $model.maxLimitText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 88)
                    .onSubmit { model.commitMaxLimitText() }
            }
            Picker("최대 속도 선택", selection: model.maxLimitBinding()) {
                ForEach(MaxLimitOption.allCases) { option in
                    Text(option.label).tag(option.rawValue)
                }
                if !MaxLimitOption.allCases.contains(where: { $0.rawValue == model.maxLimit }) {
                    Text("직접 입력 \(model.maxLimit) Kbps").tag(model.maxLimit)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .font(.caption)

            if let message = model.messageText {
                Text(message).font(.caption).foregroundStyle(Theme.error)
            }

            Divider()

            HStack {
                Spacer()
                Button("삭제…") { model.confirmUninstall = true }
                    .buttonStyle(.borderless)
                    .controlSize(.mini)
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .disabled(model.isCleaningStaleState || model.isUninstalling)
            }
            Text("macOS Network Traffic Speed Control")
                .font(.caption2)
                .foregroundStyle(Theme.secondary)
        }
        .padding(18)
        .frame(width: 340)
        .alert("Traffic Control을 삭제할까요?", isPresented: $model.confirmUninstall) {
            Button("삭제", role: .destructive) { model.uninstall() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("· 활성 제한 해제 및 pf 규칙 제거\n· 임시 헬퍼와 상태 파일 삭제\n· 앱을 휴지통으로 이동\n다른 네트워크 설정(/etc/pf.conf, 기존 dummynet 파이프)은 변경하지 않습니다.")
        }
    }

    private func speedSection(_ direction: Direction) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(
                    direction == .download ? "Download" : "Upload",
                    systemImage: direction == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill"
                )
                .font(.subheadline)
                .foregroundStyle(direction == .download ? Theme.download : Theme.upload)
                Spacer()
                TextField("Kbps", text: model.textBinding(direction))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)
                    .onSubmit { model.commitText(for: direction) }
                Text("Kbps").font(.caption).foregroundStyle(Theme.secondary)
            }
            Slider(value: model.speedBinding(direction), in: 100...Double(model.maxLimit), step: 100)
                .tint(direction == .download ? Theme.download : Theme.upload)
            Text(model.value(for: direction).displayText)
                .font(.caption)
                .foregroundStyle(Theme.secondary)
                .monospacedDigit()
        }
    }
}
