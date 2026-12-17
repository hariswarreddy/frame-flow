import AppKit
import SwiftUI

enum PlayerAction: Equatable {
    case togglePlayback, seek(Double), navigate(Int), seekFraction(Double), frame(Bool), holdRate
    case volume(Double), mute, audioCycle, audioPicker, subtitles(Bool), externalSubtitle
    case audioStudio, dialogue, night
    case subtitleDelay(Double), subtitleSize(Double), rate(Double), resetRate
    case fullscreen, escape, openFile, openFolder, queue, search, preferences, reference

    var repeats: Bool {
        switch self {
        case .seek, .volume, .frame, .rate, .subtitleDelay, .subtitleSize: return true
        default: return false
        }
    }
}

struct ShortcutBinding: Identifiable {
    enum Key: Hashable, Codable {
        case character(Character)
        case left, right, up, down, space, escape

        var symbol: String {
            switch self {
            case .left: "←"
            case .right: "→"
            case .up: "↑"
            case .down: "↓"
            case .space: "Space"
            case .escape: "Esc"
            case .character(let character): String(character).uppercased()
            }
        }

        var equivalent: KeyEquivalent {
            switch self {
            case .left: .leftArrow
            case .right: .rightArrow
            case .up: .upArrow
            case .down: .downArrow
            case .space: .space
            case .escape: .escape
            case .character(let character): KeyEquivalent(character)
            }
        }

        init?(event: NSEvent) {
            switch event.keyCode {
            case 49: self = .space
            case 53: self = .escape
            case 123: self = .left
            case 124: self = .right
            case 125: self = .down
            case 126: self = .up
            default:
                guard let string = event.characters(byApplyingModifiers: []).map({ $0.lowercased() }),
                      string.count == 1, let character = string.first else { return nil }
                self = .character(character)
            }
        }

        init(_ character: Character) { self = .character(character) }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            switch value {
            case "left": self = .left
            case "right": self = .right
            case "up": self = .up
            case "down": self = .down
            case "space": self = .space
            case "escape": self = .escape
            default:
                guard value.count == 1, let character = value.first else {
                    throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid shortcut key")
                }
                self = .character(character)
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            let value = switch self {
            case .left: "left"
            case .right: "right"
            case .up: "up"
            case .down: "down"
            case .space: "space"
            case .escape: "escape"
            case .character(let character): String(character)
            }
            try container.encode(value)
        }
    }

    let action: PlayerAction
    let title: String
    let key: Key
    let modifiers: NSEvent.ModifierFlags
    let nativeMenu: Bool

    var id: String { hint }
    var chord: ShortcutChord { ShortcutChord(key: key, modifiers: modifiers) }
    var hint: String { chord.hint }
    var locked: Bool { action == .preferences || action == .openFile || action == .escape }

    var swiftModifiers: EventModifiers {
        var result: EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        return result
    }

    init(_ action: PlayerAction, _ title: String, _ key: Key, _ modifiers: NSEvent.ModifierFlags = [], native: Bool = false) {
        self.action = action
        self.title = title
        self.key = key
        self.modifiers = modifiers
        nativeMenu = native
    }
}

enum ShortcutCatalog {
    static let groups: [(String, [ShortcutBinding])] = [
        ("Playback", [
            .init(.togglePlayback, "Play or Pause", .space), .init(.togglePlayback, "Play or Pause", .init("k")),
            .init(.seek(-10), "Back 10 Seconds", .left), .init(.seek(-10), "Back 10 Seconds", .init("j")),
            .init(.seek(10), "Forward 10 Seconds", .right), .init(.seek(10), "Forward 10 Seconds", .init("l")),
            .init(.seek(-30), "Back 30 Seconds", .left, .shift), .init(.seek(30), "Forward 30 Seconds", .right, .shift),
            .init(.seek(-60), "Back 60 Seconds", .left, .option), .init(.seek(60), "Forward 60 Seconds", .right, .option),
            .init(.navigate(-1), "Previous Media", .left, .command), .init(.navigate(1), "Next Media", .right, .command),
            .init(.frame(true), "Previous Frame While Paused", .init(",")),
            .init(.frame(false), "Next Frame While Paused", .init(".")),
            .init(.holdRate, "Hold for Faster Playback", .init("r"))
        ] + (0...9).map { .init(.seekFraction(Double($0) / 10), "Seek to \($0 * 10)%", .init(Character(String($0)))) }),
        ("Audio", [
            .init(.volume(5), "Increase Volume", .up), .init(.volume(-5), "Decrease Volume", .down),
            .init(.mute, "Toggle Mute", .init("m")), .init(.audioCycle, "Cycle Audio Tracks", .init("a")),
            .init(.audioPicker, "Open Audio Track Selector", .init("a"), .shift),
            .init(.audioStudio, "Audio Studio", .init("a"), [.command, .shift], native: true),
            .init(.dialogue, "Toggle Dialogue Enhancement", .init("d")),
            .init(.night, "Toggle Night Listening", .init("n"))
        ]),
        ("Subtitles", [
            .init(.subtitles(false), "Toggle Subtitles", .init("c")), .init(.subtitles(true), "Cycle Subtitle Tracks", .init("c"), .shift),
            .init(.externalSubtitle, "Load External Subtitle…", .init("s"), [.command, .shift], native: true),
            .init(.subtitleDelay(-0.1), "Decrease Subtitle Delay", .init("g")),
            .init(.subtitleDelay(0.1), "Increase Subtitle Delay", .init("h")),
            .init(.subtitleSize(-0.1), "Decrease Subtitle Size", .init("g"), .shift),
            .init(.subtitleSize(0.1), "Increase Subtitle Size", .init("h"), .shift)
        ]),
        ("Speed", [
            .init(.rate(-0.05), "Decrease Speed by 0.05×", .init("[")),
            .init(.rate(0.05), "Increase Speed by 0.05×", .init("]")),
            .init(.rate(-0.25), "Decrease Speed by 0.25×", .init("["), .shift),
            .init(.rate(0.25), "Increase Speed by 0.25×", .init("]"), .shift),
            .init(.resetRate, "Reset Speed to 1×", .init("\\"))
        ]),
        ("Window", [
            .init(.fullscreen, "Toggle Fullscreen", .init("f")), .init(.escape, "Close Popover or Exit Fullscreen", .escape),
            .init(.openFile, "Open File…", .init("o"), .command, native: true),
            .init(.openFolder, "Open Folder…", .init("o"), [.command, .shift], native: true),
            .init(.queue, "Toggle Media Queue", .init("b"), .command, native: true),
            .init(.search, "Search Media Queue", .init("f"), .command, native: true),
            .init(.preferences, "Settings…", .init(","), .command, native: true),
            .init(.reference, "Keyboard Shortcuts", .init("/"), .command, native: true)
        ])
    ]

    static let entries = groups.flatMap(\.1)

    static func action(key: ShortcutBinding.Key, modifiers: NSEvent.ModifierFlags) -> PlayerAction? {
        let flags = modifiers.intersection([.shift, .option, .control, .command])
        return entries.first { !$0.nativeMenu && $0.key == key && $0.modifiers == flags }?.action
    }
}

@MainActor
final class ShortcutManager {
    private let playback: PlaybackModel
    private let library: LibraryModel
    private let chrome: PlayerChrome
    private let window: PlayerWindow
    private let settings: AppSettings?
    private var heldKey: UInt16?
    private var predictedVolume: Double?
    private var predictedRate: Double?
    private var predictedDelay: Double?
    private var predictedScale: Double?
    private var lastEvent = ContinuousClock.Instant.now

    init(playback: PlaybackModel, library: LibraryModel, chrome: PlayerChrome, window: PlayerWindow, settings: AppSettings? = nil) {
        self.playback = playback
        self.library = library
        self.chrome = chrome
        self.window = window
        self.settings = settings
    }

    func releaseHold(showFeedback: Bool = false) {
        guard heldKey != nil else { return }
        heldKey = nil
        if let restored = playback.endRateHold(), showFeedback { chrome.showFeedback("Speed \(rate(restored))") }
    }

    func keyUp(_ key: UInt16) -> Bool {
        guard key == heldKey else { return false }
        releaseHold(showFeedback: true)
        return true
    }

    func keyDown(_ event: NSEvent) -> Bool {
        guard playback.item != nil, let key = ShortcutBinding.Key(event: event) else { return false }
        let action = if let settings {
            settings.shortcuts.action(for: ShortcutChord(key: key, modifiers: event.modifierFlags))
        } else {
            ShortcutCatalog.action(key: key, modifiers: event.modifierFlags)
        }
        guard let action else { return false }
        if event.isARepeat, !action.repeats { return true }
        let now = ContinuousClock.Instant.now
        if !event.isARepeat || lastEvent.duration(to: now) > .milliseconds(400) {
            predictedVolume = nil
            predictedRate = nil
            predictedDelay = nil
            predictedScale = nil
        }
        lastEvent = now

        switch action {
        case .togglePlayback:
            playback.togglePlayback()
            chrome.showFeedback(playback.transport.playing ? "Paused" : "Play")
        case .seek(let defaultAmount):
            guard playback.transport.active else { return false }
            let amount = settings?.seekAmount(defaultAmount) ?? defaultAmount
            playback.seek(by: amount)
            chrome.showFeedback("\(amount > 0 ? "+" : "")\(Int(amount)) seconds")
        case .navigate(let offset):
            guard let item = library.neighbor(of: playback.item, offset: offset) else { return true }
            releaseHold()
            playback.play(item)
            chrome.showFeedback(item.name)
        case .seekFraction(let fraction):
            guard playback.transport.active, let duration = playback.timeline.duration, duration > 0 else { return false }
            playback.engine.seek(to: duration * fraction)
            chrome.showFeedback("Seek to \(Int(fraction * 100))%")
        case .frame(let back):
            guard playback.transport.status == .paused, playback.videoVisible else { return false }
            playback.engine.stepFrame(backward: back)
            chrome.showFeedback(back ? "Previous Frame" : "Next Frame")
        case .holdRate:
            guard playback.beginRateHold() else { return false }
            heldKey = event.keyCode
            chrome.showFeedback("Speed \(rate(min(4, max(2, playback.transport.speed * 2))))")
        case .volume(let defaultAmount):
            let amount = (defaultAmount < 0 ? -1.0 : 1.0) * Double(settings?.volumeIncrement ?? 5)
            let volume = min(playback.audioStudio.volumeMaximum, max(0, (predictedVolume ?? playback.transport.volume) + amount))
            predictedVolume = volume
            playback.engine.setVolume(volume)
            chrome.showFeedback("Volume \(Int(volume.rounded()))%")
        case .mute:
            playback.toggleMute()
            chrome.showFeedback(playback.transport.muted ? "Unmuted" : "Muted")
        case .dialogue:
            guard playback.transport.active, playback.transport.audioTrack != nil else { return false }
            chrome.showFeedback(playback.audioStudio.toggleDialogue() ? "Dialogue On" : "Dialogue Off")
        case .night:
            guard playback.transport.active, playback.transport.audioTrack != nil else { return false }
            chrome.showFeedback(playback.audioStudio.toggleNight() ? "Night Listening On" : "Night Listening Off")
        case .audioCycle:
            if let title = playback.cycleAudio() { chrome.showFeedback("Audio: \(title)") }
        case .audioPicker:
            guard playback.presentationAllowsAudioPicker else { return false }
            chrome.reveal()
            chrome.popover = .audio
        case .subtitles(let cycle):
            if let message = playback.changeSubtitles(cycle: cycle) { chrome.showFeedback(message) }
        case .subtitleDelay(let amount):
            guard playback.transport.active, playback.transport.subtitleTrack != nil else { return false }
            let delay = min(60, max(-60, (predictedDelay ?? playback.transport.subtitleDelay) + amount))
            predictedDelay = delay
            playback.engine.adjustSubtitleDelay(by: amount)
            let millis = Int((delay * 1000).rounded())
            chrome.showFeedback("Subtitle delay: \(millis > 0 ? "+" : "")\(millis) ms")
        case .subtitleSize(let amount):
            guard playback.transport.active, playback.transport.subtitleTrack != nil else { return false }
            let scale = min(4, max(0.25, (predictedScale ?? playback.transport.subtitleScale) + amount))
            predictedScale = scale
            playback.engine.adjustSubtitleScale(by: amount)
            chrome.showFeedback("Subtitle size \(Int((scale * 100).rounded()))%")
        case .rate(let amount):
            let speed = min(4, max(0.25, ((predictedRate ?? playback.transport.speed) + amount) * 100 / 5).rounded() * 5 / 100)
            predictedRate = speed
            playback.setRate(speed)
            chrome.showFeedback("Speed \(rate(speed))")
        case .resetRate:
            playback.setRate(1)
            chrome.showFeedback("Speed 1×")
        case .fullscreen:
            releaseHold()
            window.toggleFullscreen()
        case .escape:
            guard chrome.fullscreen else { return false }
            releaseHold()
            window.toggleFullscreen()
        default: return false
        }

        return true
    }

    private func rate(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...2))))×"
    }
}


struct ShortcutChord: Hashable, Codable {
    let key: ShortcutBinding.Key
    private let flags: UInt

    init(key: ShortcutBinding.Key, modifiers: NSEvent.ModifierFlags) {
        self.key = key
        flags = modifiers.intersection([.command, .option, .shift, .control]).rawValue
    }

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }
    var hint: String {
        (modifiers.contains(.control) ? "⌃" : "") +
        (modifiers.contains(.option) ? "⌥" : "") +
        (modifiers.contains(.shift) ? "⇧" : "") +
        (modifiers.contains(.command) ? "⌘" : "") + key.symbol
    }
}

@Observable
@MainActor
final class ShortcutPreferences {
    private let defaults: UserDefaults
    private static let storageKey = "shortcuts.overrides"
    private(set) var overrides: [String: ShortcutChord] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([String: ShortcutChord].self, from: data) {
            let valid = stored.filter { id, chord in
                guard let entry = ShortcutCatalog.entries.first(where: { $0.id == id }) else { return false }
                return Self.restriction(chord, for: entry) == nil
            }
            let effective = ShortcutCatalog.entries.map { valid[$0.id] ?? $0.chord }
            if Set(effective).count == effective.count { overrides = valid }
        }
    }

    func chord(for entry: ShortcutBinding) -> ShortcutChord { overrides[entry.id] ?? entry.chord }

    func binding(for action: PlayerAction) -> ShortcutBinding? {
        guard let entry = ShortcutCatalog.entries.first(where: { $0.action == action && $0.nativeMenu }) else { return nil }
        let current = chord(for: entry)
        return ShortcutBinding(entry.action, entry.title, current.key, current.modifiers, native: true)
    }

    func action(for input: ShortcutChord) -> PlayerAction? {
        ShortcutCatalog.entries.first { !$0.nativeMenu && chord(for: $0) == input }?.action
    }

    func assign(_ input: ShortcutChord, to entry: ShortcutBinding) -> String? {
        if let restriction = Self.restriction(input, for: entry) { return restriction }
        if let other = ShortcutCatalog.entries.first(where: { $0.id != entry.id && chord(for: $0) == input }) {
            return "\(input.hint) is assigned to \(other.title)."
        }
        overrides[entry.id] = input == entry.chord ? nil : input
        persist()
        return nil
    }

    func restoreAll() {
        overrides.removeAll()
        defaults.removeObject(forKey: Self.storageKey)
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(overrides), forKey: Self.storageKey)
    }

    private static func restriction(_ input: ShortcutChord, for entry: ShortcutBinding) -> String? {
        if entry.locked { return "This standard shortcut is fixed." }
        if input == entry.chord { return nil }
        let flags = input.modifiers
        if input.key == .escape || flags.contains(.control) {
            return "Choose a shortcut that doesn’t use Escape or Control."
        }
        if case .character(let character) = input.key,
           character.unicodeScalars.contains(where: { $0.value < 33 || $0.value > 126 }) {
            return "Choose a letter, number, punctuation key, arrow or Space."
        }
        if entry.nativeMenu && !flags.contains(.command) {
            return "Menu shortcuts must include Command."
        }
        if flags.contains(.command) {
            // The extra modifiers leave standard Command equivalents and system shortcuts available.
            guard flags.contains([.option, .shift]), case .character(let character) = input.key,
                  character.isLetter else {
                return "Custom Command shortcuts must use Option, Shift and a letter."
            }
        }
        return nil
    }
}
