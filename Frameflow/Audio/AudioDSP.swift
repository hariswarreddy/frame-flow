import Foundation

struct AudioDSPPlan: Equatable, Sendable {
    struct Control: Equatable, Sendable {
        let target: String
        let option: String
        var value: Double
    }

    let stages: [String]
    let controls: [Control]

    var filter: String {
        let body = stages.map { stage in
            let target = stage.prefix { $0 != "=" }
            let parameters = controls.filter { $0.target == target }
                .map { "\($0.option)=\($0.value)" }.joined(separator: ":")
            guard !parameters.isEmpty else { return stage }
            let separator = stage.contains("=") ? ":" : "="
            return stage + separator + parameters
        }.joined(separator: ",")
        return "@frameflow-studio:lavfi=[\(body)]"
    }

    var graph: String {
        String(filter.dropFirst("@frameflow-studio:lavfi=[".count).dropLast())
    }

    static func make(_ raw: AudioEnhancements, volume: Double, protectPeaks: Bool = false) -> Self? {
        let settings = raw.bounded
        let bands = settings.effectiveBands
        let bass = settings.enabled ? settings.bass : 0
        let treble = settings.enabled ? settings.treble : 0
        let boost = max(1, volume / 100)
        let tone = settings.enabled && (settings.equalizer || settings.dialogue || bass != 0 || treble != 0)
        let dynamics = settings.enabled && (settings.compression || settings.night || settings.dialogue)
        let normalization = settings.enabled && settings.normalization
        let guarded = protectPeaks || boost > 1 || normalization || bands.contains { $0 > 0 } || bass > 0 || treble > 0
        let limiter = guarded || (settings.enabled && settings.limiter)
        guard tone || dynamics || normalization || limiter else { return nil }

        let positiveTone = max(0, bands.max() ?? 0) + max(0, max(bass, treble))
        let preGain = boost * pow(10, -min(10, positiveTone * 0.85) / 20)
        var stages = ["volume@input"]
        var controls = [Control(target: "volume@input", option: "volume", value: preGain)]

        if tone {
            // Keep native studio sample rates. Lower-rate speech is converted
            // before building bands above its original Nyquist frequency.
            stages.append("aformat=sample_rates=44100|48000|88200|96000|176400|192000")
            for index in bands.indices {
                let target = "equalizer@band\(index)"
                stages.append("\(target)=f=\(AudioEnhancements.frequencies[index]):t=o:w=1")
                controls.append(Control(target: target, option: "g", value: bands[index]))
            }
            for (target, fixed, gain) in [("bass@low", "f=110:t=q:w=0.7", bass),
                                         ("treble@high", "f=6000:t=q:w=0.7", treble)] {
                stages.append("\(target)=\(fixed)")
                controls.append(Control(target: target, option: "g", value: gain))
            }
        }
        if dynamics {
            let ratio = settings.night ? 4.0 : settings.compression ? 2.5 : 1.5
            let threshold = settings.night ? 0.10 : 0.18
            stages.append("acompressor@dynamics=attack=15:release=140:makeup=1")
            controls.append(Control(target: "acompressor@dynamics", option: "ratio", value: ratio))
            controls.append(Control(target: "acompressor@dynamics", option: "threshold", value: threshold))
        }
        if normalization {
            stages.append("dynaudnorm=f=100:g=3:m=2:r=0.10:p=0.85")
        }
        if limiter {
            stages.append("alimiter=limit=0.89:attack=5:release=80:level=0:latency=1")
        }
        return AudioDSPPlan(stages: stages, controls: controls)
    }

    var neutralized: Self {
        Self(stages: stages, controls: controls.map { control in
            var value = control
            switch value.option {
            case "g": value.value = 0
            case "ratio", "volume": value.value = 1
            default: break
            }
            return value
        })
    }

    func interpolate(from old: Self, fraction: Double) -> Self {
        guard stages == old.stages else { return self }
        let controls = zip(controls, old.controls).map { next, previous in
            Control(target: next.target, option: next.option,
                    value: previous.value + (next.value - previous.value) * fraction)
        }
        return Self(stages: stages, controls: controls)
    }
}

// Used only from the libmpv command queue.
struct AudioFilterSession {
    private(set) var applied: AudioDSPPlan?
    private(set) var installed: AudioDSPPlan?
    private static let label = "frameflow-studio"

    mutating func install(_ plan: AudioDSPPlan?, command: ([String]) -> Bool) -> Bool {
        guard installed != plan || applied != plan else { return true }
        if let plan {
            guard command(["af", "add", plan.filter]) else {
                _ = command(["af", "remove", "@\(Self.label)"])
                applied = nil
                installed = nil
                return false
            }
        } else if applied != nil {
            guard command(["af", "remove", "@\(Self.label)"]) else { return false }
        }
        installed = plan
        applied = plan
        return true
    }

    mutating func reapply(command: ([String]) -> Bool) -> Bool {
        guard let plan = applied, plan != installed else { return true }
        applied = installed
        return update(plan, command: command)
    }

    mutating func update(_ plan: AudioDSPPlan, command: ([String]) -> Bool) -> Bool {
        guard let applied, applied.stages == plan.stages else { return install(plan, command: command) }
        for (old, next) in zip(applied.controls, plan.controls) where abs(old.value - next.value) > 0.0001 {
            if !command(["af-command", Self.label, next.option, String(next.value), next.target]) {
                return install(plan, command: command)
            }
        }
        self.applied = plan
        return true
    }
}
