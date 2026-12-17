import Foundation
import Observation

enum ControlTimeout: Int, CaseIterable {
    case three = 3, five = 5, ten = 10, never = 0

    var delay: Duration? { self == .never ? nil : .seconds(rawValue) }
    var title: String { self == .never ? "Never" : "\(rawValue) seconds" }
}

@Observable
@MainActor
final class AppSettings {
    private let defaults: UserDefaults

    var includeHiddenMedia: Bool { didSet { defaults.set(includeHiddenMedia, forKey: "library.includeHiddenMedia") } }
    var defaultSpeed: Double { didSet { defaults.set(defaultSpeed, forKey: "playback.speed") } }
    var seekInterval: Int { didSet { defaults.set(seekInterval, forKey: "playback.seekInterval") } }
    var volumeIncrement: Int { didSet { defaults.set(volumeIncrement, forKey: "playback.volumeIncrement") } }
    var controlTimeout: ControlTimeout { didSet { defaults.set(controlTimeout.rawValue, forKey: "playback.controlTimeout") } }
    var hideCursor: Bool { didSet { defaults.set(hideCursor, forKey: "playback.hideCursor") } }
    var resumePlayback: Bool { didSet { defaults.set(resumePlayback, forKey: "playback.resume") } }
    static let defaultControlPosition = CGPoint(x: 0.5, y: 1)
    var controlPosition: CGPoint {
        didSet { defaults.set([Double(controlPosition.x), Double(controlPosition.y)], forKey: "playback.controlPosition") }
    }
    var keepDisplayAwake: Bool {
        didSet { defaults.set(keepDisplayAwake, forKey: "playback.keepDisplayAwake") }
    }
    var autoplay: Bool { didSet { defaults.set(autoplay, forKey: "playback.autoplay") } }
    let shortcuts: ShortcutPreferences

    static let seekIntervals = [5, 10, 15, 20, 30, 60]
    static let volumeIncrements = [1, 2, 5, 10, 15]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        shortcuts = ShortcutPreferences(defaults: defaults)
        includeHiddenMedia = defaults.bool(forKey: "library.includeHiddenMedia")
        let speed = defaults.double(forKey: "playback.speed")
        defaultSpeed = (0.25...4).contains(speed) ? speed : 1
        let seek = defaults.integer(forKey: "playback.seekInterval")
        seekInterval = Self.seekIntervals.contains(seek) ? seek : 10
        let volume = defaults.integer(forKey: "playback.volumeIncrement")
        volumeIncrement = Self.volumeIncrements.contains(volume) ? volume : 5
        controlTimeout = (defaults.object(forKey: "playback.controlTimeout") as? Int)
            .flatMap(ControlTimeout.init(rawValue:)) ?? .five
        hideCursor = defaults.object(forKey: "playback.hideCursor") as? Bool ?? true
        resumePlayback = defaults.object(forKey: "playback.resume") as? Bool ?? true
        if let position = defaults.array(forKey: "playback.controlPosition") as? [Double],
           position.count == 2, position.allSatisfy({ (0...1).contains($0) }) {
            controlPosition = CGPoint(x: position[0], y: position[1])
        } else {
            controlPosition = Self.defaultControlPosition
        }
        keepDisplayAwake = defaults.object(forKey: "playback.keepDisplayAwake") as? Bool ?? true
        autoplay = defaults.bool(forKey: "playback.autoplay")
    }

    func seekAmount(_ amount: Double) -> Double {
        abs(amount) == 10 ? (amount < 0 ? -1 : 1) * Double(seekInterval) : amount
    }
}
