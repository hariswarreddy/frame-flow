import Foundation
import Observation

@Observable
@MainActor
final class AudioStudio {
    private static let defaultsKey = "audio.studio.v1"
    private(set) var library: StudioPreferences
    private(set) var profile: StudioProfile = .speakers
    private(set) var route = StudioAudioRoute()
    private(set) var issue: String?
    private(set) var selectedPreset: String?
    @ObservationIgnored private let engine: MPVPlaybackEngine
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var configTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var attemptedInitialRoute = false
    @ObservationIgnored private var lastSent: StudioProfileSettings?

    init(engine: MPVPlaybackEngine, defaults: UserDefaults? = nil) {
        self.engine = engine
        self.defaults = defaults
        library = defaults?.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(StudioPreferences.self, from: $0) } ?? StudioPreferences()
        selectedPreset = matchingPreset()
        send()
    }

    deinit { configTask?.cancel(); saveTask?.cancel() }

    var settings: AudioEnhancements { library[profile].enhancements.bounded }
    var amplificationAllowed: Bool { library[profile].amplificationAllowed }
    var volumeMaximum: Double { amplificationAllowed && settings.enabled ? 200 : 100 }
    var presets: [StudioPreset] { StudioPreset.builtIn + library.presets }

    func receive(route: StudioAudioRoute, issue: String?) {
        if self.issue != issue { self.issue = issue }
        guard self.route != route else { return }
        self.route = route
        let next = library.assignments[route.profileKey] ?? .speakers
        if profile != next {
            profile = next
            selectedPreset = matchingPreset()
            send()
        }
        if !attemptedInitialRoute, !route.devices.isEmpty || library.selectedDevice == "auto" && route.system != nil {
            attemptedInitialRoute = true
            let preferred = library.selectedDevice
            if preferred != "auto", route.devices.contains(where: { $0.id == preferred }) {
                engine.selectAudioDevice(preferred)
            } else if preferred != "auto" {
                library.selectedDevice = "auto"
                saveSoon()
            }
        } else if attemptedInitialRoute, route.selected == "auto",
                  library.selectedDevice != "auto",
                  !route.devices.contains(where: { $0.id == library.selectedDevice }),
                  issue != nil {
            library.selectedDevice = "auto"
            saveSoon()
        }
    }

    func selectDevice(_ id: String) {
        library.selectedDevice = id
        attemptedInitialRoute = true
        saveSoon()
        engine.selectAudioDevice(id)
    }

    func assignProfile(_ next: StudioProfile) {
        library.assignments[route.profileKey] = next
        if profile != next { engine.cancelAmplification() }
        profile = next
        selectedPreset = matchingPreset()
        send()
        saveSoon()
    }

    func edit(_ change: (inout AudioEnhancements) -> Void) {
        var updated = settings
        change(&updated)
        library[profile].enhancements = updated.bounded
        selectedPreset = matchingPreset()
        configTask?.cancel()
        configTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(32)) }
            catch { return }
            self?.send()
        }
        saveSoon()
    }

    func setAmplificationAllowed(_ allowed: Bool) {
        library[profile].amplificationAllowed = allowed
        send()
        saveSoon()
    }

    func applyPreset(_ id: String) {
        guard let preset = presets.first(where: { $0.id == id }) else { return }
        library[profile].enhancements = preset.settings.bounded
        selectedPreset = preset.id
        send()
        saveSoon()
    }

    func reset() {
        library[profile] = StudioProfileSettings()
        selectedPreset = "flat"
        send()
        saveSoon()
    }

    @discardableResult
    func savePreset(name: String) -> String? {
        let name = cleanedName(name)
        guard !name.isEmpty else { return nil }
        let preset = StudioPreset(id: UUID().uuidString, name: name, settings: settings)
        library.presets.append(preset)
        selectedPreset = preset.id
        saveSoon()
        return preset.id
    }

    func renamePreset(_ id: String, name: String) {
        let name = cleanedName(name)
        guard !name.isEmpty, let index = library.presets.firstIndex(where: { $0.id == id }) else { return }
        library.presets[index].name = name
        saveSoon()
    }

    func updatePreset(_ id: String) {
        guard let index = library.presets.firstIndex(where: { $0.id == id }) else { return }
        library.presets[index].settings = settings
        selectedPreset = id
        saveSoon()
    }

    func deletePreset(_ id: String) {
        library.presets.removeAll { $0.id == id }
        if selectedPreset == id { selectedPreset = matchingPreset() }
        saveSoon()
    }

    func toggleDialogue() -> Bool {
        let enabled = !settings.dialogue
        edit { $0.dialogue = enabled; if enabled { $0.enabled = true } }
        return enabled
    }

    func toggleNight() -> Bool {
        let enabled = !settings.night
        edit { $0.night = enabled; if enabled { $0.enabled = true } }
        return enabled
    }

    func persist() {
        guard let defaults, let data = try? JSONEncoder().encode(library) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    private func send() {
        configTask?.cancel()
        let current = library[profile]
        if lastSent?.enhancements != current.enhancements ||
            lastSent?.amplificationAllowed != current.amplificationAllowed {
            lastSent = current
            engine.configureAudio(current)
        }
    }

    private func matchingPreset() -> String? {
        presets.first(where: { $0.settings.bounded == settings })?.id
    }

    private func cleanedName(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
    }

    private func saveSoon() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) }
            catch { return }
            self?.persist()
        }
    }
}
