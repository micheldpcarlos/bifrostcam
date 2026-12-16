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

    var colours = ColourSettings.load() {
        didSet {
            guard colours != oldValue else { return }
            colours.save()
            applyColours()
        }
    }

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var colourProcess: Process?
    @ObservationIgnored private var coloursChanged = false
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

    /// Stops, closes OBS if BifrostCam opened it, and calls back once that's done.
    func shutDown(then done: @escaping @MainActor @Sendable () -> Void) {
        guard process != nil else { return closeOBS(then: done) }
        onExit = { [weak self] in self?.closeOBS(then: done) }
        stop()
    }

    private func closeOBS(then done: @escaping @MainActor @Sendable () -> Void) {
        let process = Self.script("vcam.py", ["close"])
        process.terminationHandler = { _ in Task { @MainActor in done() } }
        do { try process.run() } catch { done() }
    }

    /// One at a time: while a slider moves, the latest position goes out when the last one is done.
    private func applyColours() {
        guard cameraIsOn else { return }
        guard colourProcess == nil else {
            coloursChanged = true
            return
        }
        coloursChanged = false
        let process = Self.script("vcam.py", ["colour"] + colours.arguments)
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.colourProcess = nil
                if self?.coloursChanged == true { self?.applyColours() }
            }
        }
        do {
            try process.run()
            colourProcess = process
        } catch {}
    }

    private static func script(_ name: String, _ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = Bundle.main.url(forResource: name, withExtension: nil)
        process.arguments = arguments
        // Apps opened from Finder don't get the shell's PATH, where Homebrew puts adb.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment = environment
        return process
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
        let process = Self.script("bifrostcam", settings.arguments)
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
            applyColours()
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
