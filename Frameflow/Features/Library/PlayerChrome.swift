import Observation

@Observable
@MainActor
final class PlayerChrome {
    enum Popover: String, Identifiable {
        case rate, audio, subtitles
        var id: Self { self }
    }

    enum Interaction: Hashable {
        case hover, timelineHover, search, timeline, timelineFocus, volume, focus, windowFocus, queueFocus, popover, accessibility, menu
    }

    private(set) var visible = true
    private(set) var fullscreen = false
    var queueVisible = false
    var searchRequest = 0
    private(set) var feedback: String?
    @ObservationIgnored private var feedbackTask: Task<Void, Never>?

    func focusSearch() {
        queueVisible = true
        searchRequest &+= 1
        reveal()
    }

    func showFeedback(_ message: String) {
        feedback = message
        feedbackTask?.cancel()
        feedbackTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1050)) }
            catch { return }
            self?.feedback = nil
        }
    }
    var popover: Popover? {
        didSet { set(.popover, active: popover != nil) }
    }

    @ObservationIgnored private var playingVideo = false
    @ObservationIgnored private var interactions: Set<Interaction> = []
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    @ObservationIgnored private let delay: Duration

    init(delay: Duration = .seconds(2.5)) {
        self.delay = delay
    }

    deinit { timeout?.cancel(); feedbackTask?.cancel() }

    var capturesKeys: Bool {
        popover != nil || !interactions.isDisjoint(with: [
            .focus, .windowFocus, .queueFocus, .search, .timeline, .timelineFocus, .volume, .menu
        ])
    }


    func set(_ interaction: Interaction, active: Bool) {
        let changed = active ? interactions.insert(interaction).inserted : interactions.remove(interaction) != nil
        if changed { reveal() }
    }

    func setPlayingVideo(_ playing: Bool) {
        guard playingVideo != playing else { return }
        playingVideo = playing
        reveal()
    }

    func setFullscreen(_ fullscreen: Bool) {
        self.fullscreen = fullscreen
        reveal()
    }

    func reveal() {
        if !visible { visible = true }
        guard playingVideo, interactions.isEmpty else {
            timeout?.cancel()
            timeout = nil
            deadline = nil
            return
        }

        deadline = .now + delay
        guard timeout == nil else { return }
        timeout = Task { [weak self] in
            while let deadline = self?.deadline, !Task.isCancelled {
                do { try await Task.sleep(until: deadline, clock: .continuous) }
                catch { return }
                guard let self else { return }
                if self.deadline == deadline {
                    self.visible = false
                    self.deadline = nil
                    self.timeout = nil
                    return
                }
            }
        }
    }
}
