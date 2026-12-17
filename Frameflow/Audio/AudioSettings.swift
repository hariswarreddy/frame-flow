import Foundation

struct AudioEnhancements: Codable, Equatable, Sendable {
    static let frequencies = [31, 63, 125, 250, 500, 1_000, 2_000, 4_000, 8_000, 16_000]
    static let gainRange = -6.0...6.0

    var enabled = true
    var equalizer = false
    var gains = [Double](repeating: 0, count: 10)
    var bass = 0.0
    var treble = 0.0
    var dialogue = false
    var compression = false
    var normalization = false
    var night = false
    var limiter = false
    var delay = 0.0

    var bounded: Self {
        var copy = self
        copy.gains = Self.frequencies.indices.map { index in
            Self.clamp(index < gains.count ? gains[index] : 0, to: Self.gainRange)
        }
        copy.bass = Self.clamp(bass, to: Self.gainRange)
        copy.treble = Self.clamp(treble, to: Self.gainRange)
        copy.delay = Self.clamp(delay, to: -0.5...0.5)
        return copy
    }

    static func clamp(_ x: Double, to range: ClosedRange<Double>) -> Double {
        x.isFinite ? min(range.upperBound, max(range.lowerBound, x)) : 0
    }

    var effectiveBands: [Double] {
        guard enabled else { return Self().gains }
        var result = equalizer ? bounded.gains : Self().gains
        if dialogue {
            result[3] -= 2
            result[6] += 2
            result[7] += 2
        }
        return result.map { Self.clamp($0, to: Self.gainRange) }
    }
}

struct StudioPreset: Codable, Equatable, Identifiable, Sendable {
    let id: String
    var name: String
    var settings: AudioEnhancements

    static let builtIn: [Self] = [
        .init(id: "flat", name: "Flat", settings: .init()),
        preset("Cinema", bands: [1, 2, 1, -1, -1, 0, 1, 2, 1, 0], dialogue: true),
        preset("Bass", bands: [2, 3, 2, 1, 0, 0, 0, 0, 0, 0]),
        preset("Voice", bands: [-4, -3, -2, -1, 0, 1, 2, 1, 0, -1], dialogue: true),
        preset("Music", bands: [0, 1, 1, 0, -1, 0, 0, 1, 1, 0]),
        preset("Night", bands: [-3, -2, -1, 0, 0, 0, 1, 1, 0, -1], night: true)
    ]

    private static func preset(_ name: String, bands: [Double], dialogue: Bool = false, night: Bool = false) -> Self {
        var settings = AudioEnhancements()
        settings.equalizer = true
        settings.gains = bands
        settings.dialogue = dialogue
        settings.night = night
        return Self(id: name.lowercased(), name: name, settings: settings)
    }
}

enum StudioProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case speakers = "Speakers", headphones = "Headphones"
    var id: Self { self }
}

struct StudioProfileSettings: Codable, Sendable {
    var enhancements = AudioEnhancements()
    var amplificationAllowed = false
}

struct StudioPreferences: Codable, Sendable {
    var speakers = StudioProfileSettings()
    var headphones = StudioProfileSettings()
    var assignments: [String: StudioProfile] = [:]
    var presets: [StudioPreset] = []
    var selectedDevice = "auto"

    subscript(profile: StudioProfile) -> StudioProfileSettings {
        get { profile == .speakers ? speakers : headphones }
        set {
            if profile == .speakers { speakers = newValue }
            else { headphones = newValue }
        }
    }
}

struct StudioAudioDevice: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
}

struct StudioAudioRoute: Equatable, Sendable {
    var devices: [StudioAudioDevice] = []
    var selected = "auto"
    var system: StudioAudioDevice?
    var driver: String?

    var profileKey: String {
        selected == "auto" ? system?.id ?? "auto" : selected
    }

    var outputName: String {
        if selected == "auto" { return system?.name ?? "System Default" }
        return devices.first { $0.id == selected }?.name ?? "System Default"
    }
}
