import Foundation
import Observation

@Observable
@MainActor
final class AppSettings {
    private static let includeHiddenKey = "library.includeHiddenMedia"
    private let defaults: UserDefaults

    var includeHiddenMedia: Bool {
        didSet { defaults.set(includeHiddenMedia, forKey: Self.includeHiddenKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        includeHiddenMedia = defaults.bool(forKey: Self.includeHiddenKey)
    }
}
