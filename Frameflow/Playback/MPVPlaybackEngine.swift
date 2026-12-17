import CoreAudio
import Foundation

// Client API calls and mutable playback state belong to queue. The OpenGL
// context has its own queue and is destroyed before the client handle.
final class MPVPlaybackEngine: PlaybackEngine, @unchecked Sendable {
    let surface = MPVVideoSurface()
    let snapshots: AsyncStream<PlaybackSnapshot>

    private let stream: AsyncStream<PlaybackSnapshot>.Continuation
    private let queue = DispatchQueue(label: "app.frameflow.mpv", qos: .userInitiated)
    private lazy var wake = MPVWakeSignal(queue: queue)
    private var handle: OpaquePointer?
    private var snapshot = PlaybackSnapshot()
    private var published = PlaybackSnapshot()
    private var item: MediaItem?
    private var requestedID: Int64?
    private var startedID: Int64?
    private var grants: [Int64: URL] = [:]
    private var subtitleGrants: [Int64: [URL]] = [:]
    private var positionUpdatePending = false
    private var playbackReady = false
    private var seekInFlight = false
    private struct SeekRequest {
        let id: UUID
        let target: Double
        var started = false
    }
    private var activeSeek: SeekRequest?
    private var queuedSeek: SeekRequest?
    private var seekWatchdog: (id: UUID, work: DispatchWorkItem)?
    private var pendingFrameSteps = 0
    private var studioSettings = StudioProfileSettings()
    private var studioFilters = AudioFilterSession()
    private var studioRevision: UInt64 = 0
    private var restoreAfterAudioReconfig: DispatchWorkItem?
    private var defaultOutputListener: AudioObjectPropertyListenerBlock?
    private var requestedVolume = 100.0
    private var configuredDelay = 0.0

    init() {
        (snapshots, stream) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        queue.async { self.configure() }
    }

    deinit {
        tearDown()
    }

    func shutdown() {
        queue.async { self.tearDown() }
    }

    func load(_ item: MediaItem) { load(item, start: nil) }

    func load(_ item: MediaItem, start: Double?) {
        queue.async { self.open(item, start: start) }
    }

    func stepFrame(backward: Bool) {
        queue.async {
            guard self.playbackReady, self.snapshot.status == .paused,
                  self.snapshot.hasVideo, let handle = self.handle else { return }
            self.pendingFrameSteps = max(-12, min(12, self.pendingFrameSteps + (backward ? -1 : 1)))
            self.serviceFrameSteps(handle)
        }
    }

    private func serviceFrameSteps(_ handle: OpaquePointer) {
        guard !seekInFlight, activeSeek == nil, queuedSeek == nil, pendingFrameSteps != 0 else { return }
        guard playbackReady, snapshot.status == .paused else {
            pendingFrameSteps = 0
            return
        }
        let count = pendingFrameSteps
        pendingFrameSteps = 0
        if Self.command(handle, ["frame-step", String(count), "seek"]) >= 0 { seekInFlight = true }
    }

    func adjustVolume(by value: Double) {
        guard value.isFinite else { return }
        queue.async { self.applyVolume(self.requestedVolume + value) }
    }
    func adjustSubtitleDelay(by value: Double) { adjust("sub-delay", by: value, in: -60...60) }
    func adjustSubtitleScale(by value: Double) { adjust("sub-scale", by: value, in: 0.25...4) }

    private func adjust(_ name: String, by value: Double, in limits: ClosedRange<Double>) {
        queue.async {
            guard let handle = self.handle, let current = Self.number(handle, name) else { return }
            var next = min(limits.upperBound, max(limits.lowerBound, current + value))
            _ = mpv_set_property(handle, name, MPV_FORMAT_DOUBLE, &next)
        }
    }

    func loadSubtitle(_ url: URL, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            guard url.isFileURL, self.playbackReady, let handle = self.handle, let id = self.requestedID else {
                completion(false)
                return
            }
            let granted = url.startAccessingSecurityScopedResource()
            let success = Self.command(handle, ["sub-add", url.path, "select"]) >= 0
            if granted {
                if success { self.subtitleGrants[id, default: []].append(url) }
                else { url.stopAccessingSecurityScopedResource() }
            }
            completion(success)
        }
    }

    func replay() {
        queue.async {
            if let item = self.item { self.open(item) }
        }
    }

    func setPaused(_ paused: Bool) {
        queue.async {
            guard self.playbackReady, let handle = self.handle else { return }
            _ = mpv_set_property_string(handle, "pause", paused ? "yes" : "no")
        }
    }

    func seek(to position: TimeInterval) {
        seek(to: position, requestID: UUID())
    }

    func seek(to position: TimeInterval, requestID: UUID) {
        queue.async {
            guard position.isFinite, self.playbackReady, self.handle != nil else {
                self.snapshot.settledSeekID = requestID
                self.publish()
                return
            }
            let target = max(0, min(position, self.snapshot.duration ?? position))
            self.pendingFrameSteps = 0
            // Keep just the newest request waiting behind the current native seek.
            self.queuedSeek = SeekRequest(id: requestID, target: target)
            self.drainEvents()
        }
    }

    private func serviceQueuedSeek(_ handle: OpaquePointer) {
        guard activeSeek == nil, let request = queuedSeek else { return }
        queuedSeek = nil
        // If a discontinuity (such as a frame step) is already in progress, let
        // mpv finish it before attributing another SEEK/PLAYBACK_RESTART pair.
        if Self.flag(handle, "seeking") ?? snapshot.seeking {
            queuedSeek = request
            armSeekWatchdog(for: request)
            return
        }
        guard playbackReady, Self.flag(handle, "seekable") != false,
              Self.command(handle, ["seek", String(request.target), "absolute+exact"]) >= 0
        else {
            settleSeek(request, handle: handle)
            return
        }
        activeSeek = request
        seekInFlight = true
        armSeekWatchdog(for: request)
    }

    private func armSeekWatchdog(for request: SeekRequest) {
        guard seekWatchdog?.id != request.id else { return }
        seekWatchdog?.work.cancel()
        let watchdog = DispatchWorkItem { [weak self] in
            guard let self, let handle = self.handle else { return }
            // Some demuxer failures never emit PLAYBACK_RESTART. This is a
            // recovery path only; a normal seek settles directly from its events.
            if self.activeSeek?.id == request.id {
                self.activeSeek = nil
                self.seekInFlight = false
            } else if self.queuedSeek?.id == request.id {
                self.queuedSeek = nil
            } else {
                return
            }
            self.settleSeek(request, handle: handle)
            self.serviceQueuedSeek(handle)
            self.publish()
        }
        seekWatchdog = (request.id, watchdog)
        queue.asyncAfter(deadline: .now() + .seconds(10), execute: watchdog)
    }

    private func settleSeek(_ request: SeekRequest, handle: OpaquePointer) {
        seekWatchdog?.work.cancel()
        seekWatchdog = nil
        snapshot.seeking = Self.flag(handle, "seeking") ?? false
        if !snapshot.seeking {
            snapshot.position = Self.number(handle, "time-pos") ?? snapshot.position
        }
        snapshot.settledSeekID = request.id
    }

    private func cancelSeeks() {
        seekWatchdog?.work.cancel()
        seekWatchdog = nil
        if let request = queuedSeek ?? activeSeek { snapshot.settledSeekID = request.id }
        activeSeek = nil
        queuedSeek = nil
        seekInFlight = false
    }

    func setSpeed(_ speed: Double) {
        setNumber("speed", speed, limits: 0.25...4)
    }

    func setVolume(_ volume: Double) {
        guard volume.isFinite else { return }
        queue.async { self.applyVolume(volume) }
    }

    func cancelAmplification() {
        queue.async {
            if self.requestedVolume > 100 { self.applyVolume(100, fade: false) }
        }
    }

    func configureAudio(_ settings: StudioProfileSettings) {
        queue.async {
            self.studioSettings = settings
            self.applyVolume(self.requestedVolume)
        }
    }

    func selectAudioDevice(_ id: String) {
        queue.async {
            guard let handle = self.handle else { return }
            guard id == "auto" || self.snapshot.audioRoute.devices.contains(where: { $0.id == id }) else {
                self.snapshot.audioIssue = "That output is unavailable."
                self.publish()
                return
            }
            guard id != self.snapshot.audioRoute.selected else { return }
            if self.requestedVolume > 100 { self.applyVolume(100, fade: false) }
            if mpv_set_property_string(handle, "audio-device", id) < 0 {
                self.snapshot.audioIssue = "Could not change the audio output."
            } else {
                self.snapshot.audioIssue = nil
            }
            self.refreshAudioRoute(handle)
            self.publish()
        }
    }

    private func applyVolume(_ value: Double, fade: Bool = true) {
        guard let handle else { return }
        let settings = studioSettings.enhancements.bounded
        let maximum = studioSettings.amplificationAllowed && settings.enabled ? 200.0 : 100.0
        requestedVolume = min(maximum, max(0, value))
        var native = min(requestedVolume, 100)
        _ = mpv_set_property(handle, "volume", MPV_FORMAT_DOUBLE, &native)

        var delay = settings.enabled ? settings.delay : 0
        if delay != configuredDelay,
           mpv_set_property(handle, "audio-delay", MPV_FORMAT_DOUBLE, &delay) >= 0 {
            configuredDelay = delay
        }

        studioRevision &+= 1
        let revision = studioRevision
        let target = AudioDSPPlan.make(settings, volume: requestedVolume)
        let command: ([String]) -> Bool = { Self.command(handle, $0) >= 0 }
        let prior = studioFilters.applied

        if !fade {
            guard studioFilters.install(target, command: command) else {
                recoverNeutralAudio(handle)
                return
            }
        } else if prior != target {
            if let prior, let target, prior.stages == target.stages, playbackReady, snapshot.audioTrack != nil {
                rampAudio(from: prior, to: target, revision: revision, step: 1)
            } else if let prior, target == nil, playbackReady, snapshot.audioTrack != nil {
                rampAudio(from: prior, to: prior.neutralized, revision: revision, step: 1, removeWhenDone: true)
            } else if let target, playbackReady, snapshot.audioTrack != nil {
                let starting = prior == nil ? target.neutralized : requestedVolume > 100
                    ? (AudioDSPPlan.make(settings, volume: 100, protectPeaks: true) ?? target) : target
                guard studioFilters.install(starting, command: command) else {
                    recoverNeutralAudio(handle)
                    return
                }
                if starting != target, starting.stages == target.stages {
                    rampAudio(from: starting, to: target, revision: revision, step: 1, delay: .milliseconds(80))
                }
            } else if !studioFilters.install(target, command: command) {
                recoverNeutralAudio(handle)
                return
            }
        }

        snapshot.volume = requestedVolume
        snapshot.audioIssue = nil
        publish()
    }

    private func rampAudio(from prior: AudioDSPPlan, to target: AudioDSPPlan, revision: UInt64, step: Int,
                           delay: DispatchTimeInterval = .milliseconds(22), removeWhenDone: Bool = false) {
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.studioRevision == revision, let handle = self.handle else { return }
            let plan = target.interpolate(from: prior, fraction: Double(step) / 4.0)
            guard self.studioFilters.update(plan, command: { Self.command(handle, $0) >= 0 }) else {
                self.recoverNeutralAudio(handle)
                return
            }
            if step < 4 {
                self.rampAudio(from: prior, to: target, revision: revision, step: step + 1, removeWhenDone: removeWhenDone)
            } else if removeWhenDone, !self.studioFilters.install(nil, command: { Self.command(handle, $0) >= 0 }) {
                self.recoverNeutralAudio(handle)
            }
        }
    }

    private func recoverNeutralAudio(_ handle: OpaquePointer) {
        let removed = Self.command(handle, ["af", "remove", "@frameflow-studio"]) >= 0
            || Self.command(handle, ["af", "clr"]) >= 0
        if !removed {
            _ = mpv_set_property_string(handle, "mute", "yes")
            snapshot.muted = true
        }
        studioFilters = AudioFilterSession()
        studioRevision &+= 1
        requestedVolume = min(100, requestedVolume)
        var volume = requestedVolume
        _ = mpv_set_property(handle, "volume", MPV_FORMAT_DOUBLE, &volume)
        var delay = 0.0
        _ = mpv_set_property(handle, "audio-delay", MPV_FORMAT_DOUBLE, &delay)
        configuredDelay = 0
        snapshot.volume = volume
        snapshot.audioIssue = removed ? "Audio processing could not be applied. Neutral playback resumed."
            : "Audio was muted because the failed processing graph could not be removed."
        publish()
    }

    private func refreshAudioRoute(_ handle: OpaquePointer) {
        var node = mpv_node()
        if mpv_get_property(handle, "audio-device-list", MPV_FORMAT_NODE, &node) >= 0 {
            defer { mpv_free_node_contents(&node) }
            if node.format == MPV_FORMAT_NODE_ARRAY, let list = node.u.list?.pointee {
                snapshot.audioRoute.devices = (0..<Int(list.num)).compactMap { index in
                    let child = list.values[index]
                    guard child.format == MPV_FORMAT_NODE_MAP, let fields = child.u.list?.pointee else { return nil }
                    var id: String?
                    var description: String?
                    for index in 0..<Int(fields.num) {
                        guard let key = fields.keys[index] else { continue }
                        switch String(cString: key) {
                        case "name": id = Self.nodeString(fields.values[index])
                        case "description": description = Self.nodeString(fields.values[index])
                        default: break
                        }
                    }
                    guard let id, id.hasPrefix("coreaudio/") else { return nil }
                    return StudioAudioDevice(id: id, name: description ?? id)
                }
            }
        }
        let previous = snapshot.audioRoute.profileKey
        snapshot.audioRoute.system = SystemAudioOutput.current()
        var selected = Self.string(handle, "audio-device") ?? "auto"
        if selected != "auto" && !snapshot.audioRoute.devices.contains(where: { $0.id == selected }) {
            if requestedVolume > 100 { applyVolume(100, fade: false) }
            _ = mpv_set_property_string(handle, "audio-device", "auto")
            selected = "auto"
            snapshot.audioIssue = "The previous output is unavailable. Following the system output."
        }
        snapshot.audioRoute.selected = selected
        snapshot.audioRoute.driver = Self.string(handle, "current-ao")
        if previous != snapshot.audioRoute.profileKey, requestedVolume > 100 { applyVolume(100, fade: false) }
    }

    private func audioReconfigured(_ handle: OpaquePointer) {
        snapshot.audioRoute.driver = Self.string(handle, "current-ao")
        if snapshot.audioRoute.driver == "null", snapshot.audioRoute.selected != "auto" {
            if requestedVolume > 100 { applyVolume(100, fade: false) }
            _ = mpv_set_property_string(handle, "audio-device", "auto")
            refreshAudioRoute(handle)
            snapshot.audioIssue = "The selected output failed. Following the system output."
        }
        restoreAfterAudioReconfig?.cancel()
        guard studioFilters.applied != studioFilters.installed else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.playbackReady, let handle = self.handle,
                  self.snapshot.audioTrack != nil else { return }
            if !self.studioFilters.reapply(command: { Self.command(handle, $0) >= 0 }) {
                self.recoverNeutralAudio(handle)
            }
        }
        restoreAfterAudioReconfig = work
        queue.asyncAfter(deadline: .now() + .milliseconds(120), execute: work)
    }

    func setMuted(_ muted: Bool) {
        queue.async {
            guard let handle = self.handle else { return }
            _ = mpv_set_property_string(handle, "mute", muted ? "yes" : "no")
        }
    }

    func selectTrack(_ id: Int64?, kind: PlaybackTrack.Kind) {
        queue.async {
            guard self.playbackReady, let handle = self.handle else { return }
            _ = mpv_set_property_string(handle, kind == .audio ? "aid" : "sid", id.map(String.init) ?? "no")
        }
    }

    func stop() {
        queue.async {
            guard let handle = self.handle, self.item != nil else { return }
            _ = Self.command(handle, ["stop"])
            self.requestedID = nil
            self.resetMedia()
            self.snapshot.status = .stopped
            self.publish()
        }
    }

    func diagnostics() async -> PlaybackDiagnostics {
        await withCheckedContinuation { continuation in
            queue.async {
                let handle = self.handle
                continuation.resume(returning: PlaybackDiagnostics(
                    version: handle.flatMap { Self.string($0, "mpv-version") },
                    hardwareDecoder: handle.flatMap { Self.string($0, "hwdec-current") },
                    pitchCorrection: handle.flatMap { Self.flag($0, "audio-pitch-correction") },
                    audioOutput: handle.flatMap { Self.string($0, "current-ao") },
                    audioFilter: handle.flatMap { Self.string($0, "af") },
                    nativeVolume: handle.flatMap { Self.number($0, "volume") },
                    audioDelay: handle.flatMap { Self.number($0, "audio-delay") },
                    avSync: handle.flatMap { Self.number($0, "avsync") },
                    position: handle.flatMap { Self.number($0, "time-pos") },
                    videoDrops: handle.flatMap { Self.integer($0, "frame-drop-count") },
                    decoderDrops: handle.flatMap { Self.integer($0, "decoder-frame-drop-count") },
                    presentedFrames: self.surface.presentedFrames
                ))
            }
        }
    }

    private func configure() {
        guard let handle = mpv_create() else {
            fail("Could not create the playback engine.")
            return
        }

        do {
            for (name, value) in [
                ("config", "no"), ("idle", "yes"), ("vo", "libmpv"), ("audio-fallback-to-null", "yes"),
                ("hwdec", "videotoolbox-copy"), ("audio-pitch-correction", "yes"),
                ("volume-max", "100"), ("input-default-bindings", "no"), ("osc", "no"),
                ("load-scripts", "no"), ("ytdl", "no"), ("autoload-files", "no"),
                ("load-unsafe-playlists", "no")
            ] {
                try MPVFailure.check(mpv_set_option_string(handle, name, value))
            }
            try MPVFailure.check(mpv_initialize(handle))
            try surface.start(player: handle)
        } catch {
            mpv_terminate_destroy(handle)
            fail("Could not initialize playback. \(error.localizedDescription)")
            return
        }

        self.handle = handle
        wake.source.setEventHandler { [weak self] in self?.drainEvents() }
        wake.source.activate()
        mpv_set_wakeup_callback(handle, MPVWakeSignal.notify, wake.pointer)

        for (index, property) in [
            "time-pos", "duration", "pause", "speed", "volume", "mute",
            "track-list", "vid", "seeking", "idle-active", "sub-delay", "sub-scale", "audio-device-list", "audio-device"
        ].enumerated() {
            _ = mpv_observe_property(handle, UInt64(index), property, MPV_FORMAT_NONE)
        }
        refreshAudioRoute(handle)
        var address = SystemAudioOutput.defaultAddress
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, let handle = self.handle else { return }
            self.refreshAudioRoute(handle)
            self.publish()
        }
        if AudioObjectAddPropertyListenerBlock(SystemAudioOutput.system, &address, queue, listener) == noErr {
            defaultOutputListener = listener
        }
        publish()
    }

    private func open(_ item: MediaItem, start: Double? = nil) {
        guard let handle else {
            if case .failed = snapshot.status { return }
            fail("The playback engine is unavailable.")
            return
        }

        _ = Self.command(handle, ["stop"])
        requestedID = nil
        resetMedia()
        studioRevision &+= 1
        let plan = AudioDSPPlan.make(studioSettings.enhancements, volume: requestedVolume)
        if !studioFilters.install(plan, command: { Self.command(handle, $0) >= 0 }) { recoverNeutralAudio(handle) }
        self.item = item
        snapshot.mediaURL = item.id

        guard item.url.isFileURL, item.accessURL.isFileURL else {
            fail("Choose a local audio or video file.")
            return
        }

        let hasGrant = item.accessURL.startAccessingSecurityScopedResource()
        do {
            try MPVFailure.check(mpv_set_property_string(handle, "pause", "no"))
            var options = "aid=auto,sid=auto"
            if let start, start.isFinite, start > 0 { options += ",start=\(start)" }
            try MPVFailure.check(Self.command(handle, [
                "loadfile", item.url.path, "replace", "-1", options
            ]))
            guard let id = Self.integer(handle, "playlist/0/id") else {
                _ = Self.command(handle, ["stop"])
                throw MPVFailure("The selected file did not enter the playback queue.")
            }
            requestedID = id
            if hasGrant { grants[id] = item.accessURL }
            snapshot.status = .loading
            publish()
        } catch {
            if hasGrant { item.accessURL.stopAccessingSecurityScopedResource() }
            fail("Could not open this file. \(error.localizedDescription)")
        }
    }

    private func drainEvents() {
        guard let handle else { return }

        while let event = mpv_wait_event(handle, 0)?.pointee, event.event_id != MPV_EVENT_NONE {
            switch event.event_id {
            case MPV_EVENT_START_FILE:
                startedID = event.data?.assumingMemoryBound(to: mpv_event_start_file.self).pointee.playlist_entry_id
                for id in Set(grants.keys).union(subtitleGrants.keys) where id != startedID && id != requestedID {
                    releaseGrant(id)
                }
            case MPV_EVENT_FILE_LOADED:
                if startedID != nil, startedID == requestedID {
                    playbackReady = true
                    readMediaProperties(handle)
                }
            case MPV_EVENT_SEEK:
                snapshot.seeking = true
                activeSeek?.started = true
            case MPV_EVENT_PLAYBACK_RESTART:
                if playbackReady {
                    snapshot.seeking = Self.flag(handle, "seeking") ?? false
                    if !snapshot.seeking, let seek = activeSeek, seek.started {
                        activeSeek = nil
                        settleSeek(seek, handle: handle)
                    } else if !snapshot.seeking, activeSeek == nil {
                        snapshot.position = Self.number(handle, "time-pos") ?? snapshot.position
                    }
                    if activeSeek == nil { seekInFlight = false }
                }
            case MPV_EVENT_AUDIO_RECONFIG:
                audioReconfigured(handle)
            case MPV_EVENT_END_FILE:
                if let end = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee {
                    endFile(end, handle: handle)
                    releaseGrant(end.playlist_entry_id)
                }
            case MPV_EVENT_PROPERTY_CHANGE:
                if let name = event.data?.assumingMemoryBound(to: mpv_event_property.self).pointee.name {
                    propertyChanged(String(cString: name), handle: handle)
                }
            case MPV_EVENT_QUEUE_OVERFLOW:
                readMediaProperties(handle)
                if let seek = activeSeek {
                    if Self.flag(handle, "seeking") == false {
                        activeSeek = nil
                        seekInFlight = false
                        settleSeek(seek, handle: handle)
                    } else {
                        activeSeek?.started = true
                    }
                }
            default:
                break
            }
        }
        serviceQueuedSeek(handle)
        serviceFrameSteps(handle)
        publish()
    }

    private func endFile(_ end: mpv_event_end_file, handle: OpaquePointer) {
        guard end.playlist_entry_id == requestedID else { return }
        requestedID = nil
        playbackReady = false
        cancelSeeks()
        snapshot.seeking = false
        switch end.reason {
        case MPV_END_FILE_REASON_EOF:
            snapshot.position = snapshot.duration ?? snapshot.position
            snapshot.status = .ended
        case MPV_END_FILE_REASON_ERROR:
            fail("Could not play this file. \(String(cString: mpv_error_string(end.error)))")
        case MPV_END_FILE_REASON_REDIRECT:
            _ = Self.command(handle, ["stop"])
            fail("Choose an audio or video file directly.")
        default:
            snapshot.status = .stopped
        }
    }

    private func propertyChanged(_ property: String, handle: OpaquePointer) {
        switch property {
        case "time-pos":
            if playbackReady { schedulePositionUpdate() }
        case "speed":
            snapshot.speed = Self.number(handle, property) ?? snapshot.speed
        case "volume":
            if requestedVolume <= 100 { snapshot.volume = Self.number(handle, property) ?? snapshot.volume }
        case "audio-device-list", "audio-device":
            refreshAudioRoute(handle)
        case "sub-delay":
            snapshot.subtitleDelay = Self.number(handle, property) ?? snapshot.subtitleDelay
        case "sub-scale":
            snapshot.subtitleScale = Self.number(handle, property) ?? snapshot.subtitleScale
        case "mute":
            snapshot.muted = Self.flag(handle, property) ?? snapshot.muted
        case "idle-active":
            if requestedID == nil, Self.flag(handle, property) == true {
                for id in Set(grants.keys).union(subtitleGrants.keys) { releaseGrant(id) }
            }
        default:
            guard playbackReady else { return }
            switch property {
            case "duration":
                snapshot.duration = Self.number(handle, property)
            case "pause":
                snapshot.status = Self.flag(handle, property) == true ? .paused : .playing
            case "seeking":
                snapshot.seeking = Self.flag(handle, property) ?? false
                if !snapshot.seeking && activeSeek == nil {
                    snapshot.position = Self.number(handle, "time-pos") ?? snapshot.position
                }
            case "track-list":
                readTracks(handle)
            case "vid":
                snapshot.hasVideo = Self.integer(handle, "vid") != nil
            default:
                break
            }
        }
    }

    private func schedulePositionUpdate() {
        guard !positionUpdatePending else { return }
        positionUpdatePending = true
        queue.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak self] in
            guard let self else { return }
            self.positionUpdatePending = false
            guard self.playbackReady, self.activeSeek == nil, !self.snapshot.seeking,
                  let handle = self.handle else { return }
            self.snapshot.position = Self.number(handle, "time-pos") ?? self.snapshot.position
            self.publish()
        }
    }

    private func readMediaProperties(_ handle: OpaquePointer) {
        guard playbackReady else { return }
        if activeSeek == nil { snapshot.position = Self.number(handle, "time-pos") ?? 0 }
        snapshot.duration = Self.number(handle, "duration")
        snapshot.status = Self.flag(handle, "pause") == true ? .paused : .playing
        snapshot.hasVideo = Self.integer(handle, "vid") != nil
        readTracks(handle)
    }

    private func readTracks(_ handle: OpaquePointer) {
        var node = mpv_node()
        guard mpv_get_property(handle, "track-list", MPV_FORMAT_NODE, &node) >= 0 else { return }
        defer { mpv_free_node_contents(&node) }
        guard node.format == MPV_FORMAT_NODE_ARRAY, let list = node.u.list?.pointee else { return }

        snapshot.tracks = []
        snapshot.audioTrack = nil
        snapshot.subtitleTrack = nil
        for index in 0..<Int(list.num) {
            let track = list.values[index]
            guard track.format == MPV_FORMAT_NODE_MAP, let map = track.u.list?.pointee else { continue }
            var values: [String: mpv_node] = [:]
            for field in 0..<Int(map.num) {
                if let key = map.keys[field] {
                    values[String(cString: key)] = map.values[field]
                }
            }
            guard let type = Self.nodeString(values["type"]),
                  let kind = PlaybackTrack.Kind(rawValue: type),
                  let id = values["id"], id.format == MPV_FORMAT_INT64 else { continue }
            let title = Self.nodeString(values["title"]) ?? Self.nodeString(values["lang"])
                ?? (kind == .audio ? "Audio \(id.u.int64)" : "Subtitle \(id.u.int64)")
            snapshot.tracks.append(PlaybackTrack(id: id.u.int64, kind: kind, title: title))
            if let selected = values["selected"], selected.format == MPV_FORMAT_FLAG, selected.u.flag != 0 {
                if kind == .audio { snapshot.audioTrack = id.u.int64 }
                else { snapshot.subtitleTrack = id.u.int64 }
            }
        }
    }

    private func setNumber(_ name: String, _ value: Double, limits: ClosedRange<Double>) {
        guard value.isFinite else { return }
        queue.async {
            guard let handle = self.handle else { return }
            var clamped = min(max(value, limits.lowerBound), limits.upperBound)
            _ = mpv_set_property(handle, name, MPV_FORMAT_DOUBLE, &clamped)
        }
    }

    private func resetMedia() {
        playbackReady = false
        cancelSeeks()
        pendingFrameSteps = 0
        snapshot.position = 0
        snapshot.duration = nil
        snapshot.hasVideo = false
        snapshot.seeking = false
        snapshot.tracks = []
        snapshot.audioTrack = nil
        snapshot.subtitleTrack = nil
    }

    private func fail(_ message: String) {
        resetMedia()
        snapshot.status = .failed(message)
        publish()
    }

    private func publish() {
        guard snapshot != published else { return }
        published = snapshot
        stream.yield(snapshot)
    }

    private func releaseGrant(_ id: Int64) {
        grants.removeValue(forKey: id)?.stopAccessingSecurityScopedResource()
        for url in subtitleGrants.removeValue(forKey: id) ?? [] { url.stopAccessingSecurityScopedResource() }
    }

    private func tearDown() {
        cancelSeeks()
        if let listener = defaultOutputListener {
            var address = SystemAudioOutput.defaultAddress
            AudioObjectRemovePropertyListenerBlock(SystemAudioOutput.system, &address, queue, listener)
            defaultOutputListener = nil
        }
        restoreAfterAudioReconfig?.cancel()
        guard let handle else {
            stream.finish()
            return
        }
        self.handle = nil
        mpv_set_wakeup_callback(handle, nil, nil)
        wake.source.cancel()
        surface.shutdown()
        mpv_terminate_destroy(handle)
        for id in Set(grants.keys).union(subtitleGrants.keys) { releaseGrant(id) }
        stream.finish()
    }

    private static func command(_ handle: OpaquePointer, _ arguments: [String]) -> Int32 {
        let storage = arguments.compactMap { strdup($0) }
        defer { for string in storage { free(string) } }
        guard storage.count == arguments.count else { return MPV_ERROR_NOMEM.rawValue }
        var pointers: [UnsafePointer<CChar>?] = storage.map { UnsafePointer($0) }
        pointers.append(nil)
        return mpv_command(handle, &pointers)
    }

    private static func nodeString(_ node: mpv_node?) -> String? {
        guard let node, node.format == MPV_FORMAT_STRING, let value = node.u.string else { return nil }
        return String(cString: value)
    }

    private static func string(_ handle: OpaquePointer, _ property: String) -> String? {
        guard let value = mpv_get_property_string(handle, property) else { return nil }
        defer { mpv_free(value) }
        return String(cString: value)
    }

    private static func integer(_ handle: OpaquePointer, _ property: String) -> Int64? {
        var value: Int64 = 0
        return mpv_get_property(handle, property, MPV_FORMAT_INT64, &value) >= 0 ? value : nil
    }

    private static func number(_ handle: OpaquePointer, _ property: String) -> Double? {
        var value = 0.0
        let result = mpv_get_property(handle, property, MPV_FORMAT_DOUBLE, &value)
        return result >= 0 && value.isFinite ? value : nil
    }

    private static func flag(_ handle: OpaquePointer, _ property: String) -> Bool? {
        var value: Int32 = 0
        return mpv_get_property(handle, property, MPV_FORMAT_FLAG, &value) >= 0 ? value != 0 : nil
    }
}
