import Foundation
import Observation

/// Runs the bundled `bifrostcam` script and follows what it prints.
@MainActor @Observable
final class Streamer {
    enum Status: Equatable {
        case stopped, waitingForPhone, starting, live
        case attention(String)
    }

    private(set) var status = Status.stopped
    private(set) var isOn = false

    var settings = StreamSettings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if isOn { restartSoon() }
        }
    }

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var pendingRestart: Task<Void, Never>?
    @ObservationIgnored private var onExit: (() -> Void)?
    @ObservationIgnored private var cameraIsOn = false

    func start() {
        isOn = true
        status = .starting
        // A run that is still closing starts the next one when it exits.
        guard process == nil else { return }
        cameraIsOn = false
        launch()
    }

    func stop() {
        isOn = false
        pendingRestart?.cancel()
        status = .stopped
        process?.terminate()
    }

    /// Stops and calls back once the phone app has been closed.
    func shutDown(then done: @escaping () -> Void) {
        guard process != nil else { return done() }
        onExit = done
        stop()
    }

    /// The phone only reads its settings when a stream starts. Waits for a slider to settle.
    private func restartSoon() {
        pendingRestart?.cancel()
        pendingRestart = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, isOn else { return }
            status = .starting
            if let process { process.terminate() } else { start() }
        }
    }

    private func launch() {
        let process = Process()
        process.executableURL = Bundle.main.url(forResource: "bifrostcam", withExtension: nil)
        process.arguments = settings.arguments
        // Apps opened from Finder don't get the shell's PATH, where Homebrew puts adb.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let lines = pipe.fileHandleForReading.bytes.lines
        process.terminationHandler = { [weak self] process in
            let failed = process.terminationStatus != 0
            Task { @MainActor in
                // Leaves time to read the error it printed last.
                if failed { try? await Task.sleep(for: .milliseconds(200)) }
                self?.exited(failed: failed)
            }
        }
        do {
            try process.run()
        } catch {
            isOn = false
            status = .attention(error.localizedDescription)
            return
        }
        self.process = process
        Task { [weak self] in
            do {
                for try await line in lines {
                    guard let self, self.process === process else { return }
                    self.read(line)
                }
            } catch {}
        }
    }

    private func read(_ line: String) {
        guard isOn else { return }
        if line.hasPrefix("Waiting for a phone") || line.hasPrefix("Phone disconnected") {
            status = .waitingForPhone
        } else if line.hasPrefix("Phone connected") {
            status = cameraIsOn ? .live : .starting
        } else if line.hasPrefix("bifrostcam: virtual camera on") {
            cameraIsOn = true
            status = .live
        } else if line.hasPrefix("bifrostcam: ") {
            let message = line.dropFirst("bifrostcam: ".count)
            status = .attention(message.prefix(1).uppercased() + message.dropFirst())
        }
    }

    private func exited(failed: Bool) {
        process = nil
        if let onExit { return onExit() }
        guard isOn else { return }
        if failed {
            isOn = false
            if case .attention = status { return }
            status = .attention("BifrostCam stopped unexpectedly.")
        } else {
            start()
        }
    }
}
