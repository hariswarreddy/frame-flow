import Foundation
import IOKit.pwr_mgt
import os

@MainActor
final class PlaybackPowerManager {
    static let assertionName = "Frameflow video playback"
    private static let logger = Logger(subsystem: "app.frameflow.player", category: "Power")
    private var assertion: IOPMAssertionID?

    func setRequired(_ required: Bool) {
        if required {
            guard assertion == nil else { return }
            var id = IOPMAssertionID(kIOPMNullAssertionID)
            // Swift does not import the SDK's CFSTR macro for this assertion type.
            let result = IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString,
                                                     IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     Self.assertionName as CFString, &id)
            if result == kIOReturnSuccess {
                assertion = id
            } else {
                Self.logger.error("Could not create display sleep assertion: \(result)")
            }
        } else if let id = assertion {
            let result = IOPMAssertionRelease(id)
            if result == kIOReturnSuccess || result == kIOReturnNotFound {
                assertion = nil
            } else {
                // Keep the ID so the next lifecycle event can retry the release.
                Self.logger.error("Could not release display sleep assertion: \(result)")
            }
        }
    }

    deinit {
        if let id = assertion { IOPMAssertionRelease(id) }
    }
}
