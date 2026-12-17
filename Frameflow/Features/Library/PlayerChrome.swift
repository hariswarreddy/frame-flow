import Observation

@Observable
@MainActor
final class PlayerChrome {
    enum Popover: String, Identifiable {
        case rate, audio, subtitles
        var id: Self { self }
    }

    enum Interaction: Hashable {
        case search, timeline, timelineFocus, panelDrag, volume, focus, windowFocus, queueFocus, popover, accessibility, menu
    }

    private(set) var visible = true
    private(set) var fullscreen = false
    private(set) var shouldHideCursor = false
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

    @ObservationIgnored private var playing = false
    @ObservationIgnored private var interactions: Set<Interaction> = []
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var deadline: ContinuousClock.Instant?
    @ObservationIgnored private var delay: Duration?
    @ObservationIgnored private var hidesCursor = true

    init(delay: Duration? = .seconds(5), hidesCursor: Bool = true) {
        self.delay = delay
        self.hidesCursor = hidesCursor
    }

    deinit { timeout?.cancel(); feedbackTask?.cancel() }

    var allowsPlaybackFocus: Bool {
        popover == nil && interactions.isDisjoint(with: [.search, .queueFocus, .windowFocus, .menu, .accessibility])
    }

    var capturesKeys: Bool {
        popover != nil || !interactions.isDisjoint(with: [
            .focus, .windowFocus, .queueFocus, .search, .timeline, .timelineFocus, .panelDrag, .volume, .menu
        ])
    }


    func set(_ interaction: Interaction, active: Bool) {
        let changed = active ? interactions.insert(interaction).inserted : interactions.remove(interaction) != nil
        if changed { reveal() }
    }

    func setPlaying(_ playing: Bool) {
        guard self.playing != playing else { return }
        self.playing = playing
        reveal()
    }

    func configure(delay: Duration?, hidesCursor: Bool) {
        let durationChanged = self.delay != delay
        self.delay = delay
        self.hidesCursor = hidesCursor
        if durationChanged { reveal() }
        else { shouldHideCursor = hidesCursor && !visible }
    }

    func setFullscreen(_ fullscreen: Bool) {
        self.fullscreen = fullscreen
        reveal()
    }

    func reveal() {
        if !visible { visible = true }
        if shouldHideCursor { shouldHideCursor = false }
        guard playing, interactions.isEmpty, let delay else {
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
                    self.shouldHideCursor = self.hidesCursor
                    self.deadline = nil
                    self.timeout = nil
                    return
                }
            }
        }
    }
}
