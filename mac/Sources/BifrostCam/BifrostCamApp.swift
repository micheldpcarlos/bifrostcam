import SwiftUI

@main
struct BifrostCamApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("BifrostCam", systemImage: delegate.streamer.isOn ? "video.fill" : "video") {
            Menu(streamer: delegate.streamer)
        }
        Window("BifrostCam", id: "settings") {
            SettingsView(streamer: delegate.streamer)
                .onDisappear { NSApp.setActivationPolicy(.accessory) }
        }
        .windowResizability(.contentSize)
    }
}

private struct Menu: View {
    let streamer: Streamer
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(streamer.status.label)
        Button(streamer.isOn ? "Stop Camera" : "Start Camera") {
            streamer.isOn ? streamer.stop() : streamer.start()
        }
        Picker("Phone Camera", selection: Bindable(streamer).settings.camera) {
            Text("Back").tag(StreamSettings.Camera.back)
            Text("Front").tag(StreamSettings.Camera.front)
        }
        Divider()
        Button("Settings…") {
            // Without a Dock icon, macOS may leave the window behind other apps.
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "settings")
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(",")
        Button("Quit BifrostCam") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor let streamer = Streamer()

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        streamer.shutDown { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

extension Streamer.Status {
    var label: String {
        switch self {
        case .stopped: "Camera is off"
        case .waitingForPhone: "Plug in the phone and unlock it"
        case .starting: "Starting…"
        case .live: "Live as OBS Virtual Camera"
        case .attention(let message): message
        }
    }
}
