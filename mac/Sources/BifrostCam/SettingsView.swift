import AVFoundation
import SwiftUI

struct SettingsView: View {
    @Bindable var streamer: Streamer

    var body: some View {
        VStack(spacing: 0) {
            preview
                .frame(width: 560, height: 315)
                .background(.black)
            controls
        }
        .fixedSize()
    }

    @ViewBuilder private var preview: some View {
        if streamer.status == .live {
            if AVCaptureDevice.authorizationStatus(for: .video) == .denied {
                message("Allow BifrostCam under System Settings > Privacy & Security > Camera to see a preview.")
            } else {
                Preview()
            }
        } else {
            message(streamer.status.label)
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.white.opacity(0.8))
            .multilineTextAlignment(.center)
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        Form {
            Section {
                Toggle("Camera on", isOn: Binding(
                    get: { streamer.isOn },
                    set: { $0 ? streamer.start() : streamer.stop() }
                ))
                Picker("Phone camera", selection: $streamer.settings.camera) {
                    Text("Back").tag(StreamSettings.Camera.back)
                    Text("Front").tag(StreamSettings.Camera.front)
                }
                .pickerStyle(.segmented)
            }
            Section("Picture") {
                slider("Exposure", value: $streamer.settings.exposure, in: -2...2, step: 0.25,
                       label: String(format: "%+.2f", streamer.settings.exposure))
                if streamer.settings.camera == .back {
                    Toggle("Autofocus", isOn: $streamer.settings.autofocus)
                    if !streamer.settings.autofocus {
                        slider("Focus distance", value: $streamer.settings.focusMetres, in: 0.1...3, step: 0.1,
                               label: String(format: "%.1f m", streamer.settings.focusMetres))
                    }
                }
            }
            Section {
                Picker("Resolution", selection: $streamer.settings.size) {
                    Text("1080p").tag("1920x1080")
                    Text("720p").tag("1280x720")
                }
                Picker("Frame rate", selection: $streamer.settings.fps) {
                    ForEach([60, 30, 24, 20, 15], id: \.self) { Text("\($0) fps").tag($0) }
                }
                slider("Bitrate", value: $streamer.settings.bitrate, in: 2...20, step: 1,
                       label: "\(Int(streamer.settings.bitrate)) Mbps")
                Button("Restore Defaults") { streamer.settings = StreamSettings() }
                    .disabled(streamer.settings == StreamSettings())
            } header: {
                Text("Video")
            } footer: {
                Text("Lower frame rates keep the phone cooler, but add delay. The picture pauses for a moment after each change.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: 550)
    }

    private func slider(
        _ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, label: String
    ) -> some View {
        LabeledContent(title) {
            HStack {
                // Rounded here because Slider's own step draws a tick mark for every stop.
                Slider(value: Binding(
                    get: { value.wrappedValue },
                    set: { value.wrappedValue = ($0 / step).rounded() * step }
                ), in: range)
                .accessibilityLabel(title)
                Text(label).monospacedDigit().frame(width: 64, alignment: .trailing)
            }
            .frame(width: 300)
        }
    }
}
