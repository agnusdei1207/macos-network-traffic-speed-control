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
                        .foregroundStyle(model.isEnabled ? .green : .secondary)
                }
                .toggleStyle(.switch)
                Spacer()
                Toggle("Split Up/Down", isOn: $model.split)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            if model.isEnabled {
                Label(
                    model.split
                        ? "Down \(model.download.displayText) · Up \(model.upload.displayText)"
                        : "Active \(model.download.displayText)",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.callout)
                .foregroundStyle(.green)
            }

            Divider()

            speedSection(.download)
            if model.split { speedSection(.upload) }

            if !model.split {
                Text("Presets").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(Preset.allCases, id: \.self) { preset in
                        Button(preset.label) { model.applyPreset(preset) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .tint(model.download == preset.speed ? .blue : .secondary)
                    }
                }
            }

            if let message = model.message {
                Text(message).font(.caption).foregroundStyle(.red)
            }

            Divider()
            Text("macOS Network Traffic Speed Control")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 340)
    }

    private func speedSection(_ direction: Direction) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(
                    direction == .download ? "Download" : "Upload",
                    systemImage: direction == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill"
                )
                .font(.subheadline)
                Spacer()
                TextField("Kbps", text: model.textBinding(direction))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 76)
                    .onSubmit { model.commitText(for: direction) }
                Text("Kbps").font(.caption).foregroundStyle(.secondary)
            }
            Slider(value: model.speedBinding(direction), in: 100...1_000_000, step: 100)
            Text(model.value(for: direction).displayText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}
