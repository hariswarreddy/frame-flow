import Foundation

struct MPVFailure: LocalizedError {
    let errorDescription: String

    init(_ description: String) {
        errorDescription = description
    }

    static func check(_ code: Int32) throws {
        guard code < 0 else { return }
        throw MPVFailure(String(cString: mpv_error_string(code)))
    }
}

// libmpv callbacks can run while its locks are held. They only signal the queue.
final class MPVWakeSignal: Sendable {
    let source: any DispatchSourceUserDataAdd

    init(queue: DispatchQueue) {
        source = DispatchSource.makeUserDataAddSource(queue: queue)
    }

    var pointer: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    static let notify: @convention(c) (UnsafeMutableRawPointer?) -> Void = { pointer in
        guard let pointer else { return }
        Unmanaged<MPVWakeSignal>.fromOpaque(pointer).takeUnretainedValue().source.add(data: 1)
    }
}
