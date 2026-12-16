import Foundation

/// Adjusted by OBS on the Mac, so unlike StreamSettings a change doesn't restart the stream.
/// Each goes from -100 to 100, and 0 leaves the picture as the phone sends it.
struct ColourSettings: Codable, Equatable {
    var saturation = 0.0
    var contrast = 0.0
    var brightness = 0.0

    var arguments: [String] { [saturation, contrast, brightness].map { "\(Int($0))" } }

    private static let key = "colourSettings"

    static func load() -> ColourSettings {
        UserDefaults.standard.data(forKey: key)
            .flatMap { try? JSONDecoder().decode(ColourSettings.self, from: $0) } ?? ColourSettings()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
