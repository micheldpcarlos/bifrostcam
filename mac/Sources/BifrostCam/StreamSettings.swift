import Foundation

struct StreamSettings: Codable, Equatable {
    enum Camera: String, Codable { case back, front }

    var camera = Camera.back
    var size = "1920x1080"
    var fps = 60
    var bitrate = 12.0
    var exposure = 0.0
    var autofocus = true
    var focusMetres = 0.6

    var arguments: [String] {
        var arguments = [
            "--camera", camera.rawValue,
            "--size", size,
            "--fps", "\(fps)",
            "--bitrate", "\(Int(bitrate))",
            "--ev", String(format: "%.2f", exposure),
        ]
        if !autofocus && camera == .back {
            arguments += ["--focus", String(format: "%.2f", focusMetres)]
        }
        return arguments
    }

    private static let key = "streamSettings"

    static func load() -> StreamSettings {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(StreamSettings.self, from: $0) } ?? StreamSettings()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
