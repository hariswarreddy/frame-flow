import AppKit
import OpenGL
import os
import SwiftUI

// CGL serializes drawable changes with GL work. The render handle lives on renderQueue.
final class MPVVideoSurface: @unchecked Sendable {
    private struct Drawable {
        var width: Int32 = 0
        var height: Int32 = 0
        var revision: UInt64 = 0
    }

    private let renderQueue = DispatchQueue(label: "app.frameflow.render", qos: .userInteractive)
    private let wake: MPVWakeSignal
    private let drawable = OSAllocatedUnfairLock(initialState: Drawable())
    private let presented = OSAllocatedUnfairLock(initialState: UInt64(0))
    private let context: NSOpenGLContext?
    private var renderer: OpaquePointer?
    private var lastRevision: UInt64 = 0

    init() {
        wake = MPVWakeSignal(queue: renderQueue)
        let attributes: [NSOpenGLPixelFormatAttribute] = [
            UInt32(NSOpenGLPFAOpenGLProfile), UInt32(NSOpenGLProfileVersion3_2Core),
            UInt32(NSOpenGLPFAColorSize), 24, UInt32(NSOpenGLPFADoubleBuffer),
            UInt32(NSOpenGLPFAAccelerated), 0
        ]
        if let format = NSOpenGLPixelFormat(attributes: attributes) {
            context = NSOpenGLContext(format: format, share: nil)
        } else {
            context = nil
        }

        wake.source.setEventHandler { [weak self] in self?.draw() }
        wake.source.activate()
    }

    var presentedFrames: UInt64 { presented.withLock { $0 } }

    func start(player: OpaquePointer) throws {
        // This is called by the command worker before it accepts a load.
        try renderQueue.sync {
            guard let context else { throw MPVFailure("Could not create an OpenGL video surface.") }
            try withCurrentContext(context) {
                var swapInterval: GLint = 1
                context.setValues(&swapInterval, for: .swapInterval)
                try MPVFailure.check(frameflow_create_renderer(&renderer, player))
                mpv_render_context_set_update_callback(renderer, MPVWakeSignal.notify, wake.pointer)
            }
        }
    }

    func shutdown() {
        renderQueue.sync {
            guard let renderer, let context else { return }
            withCurrentContext(context) {
                mpv_render_context_set_update_callback(renderer, nil, nil)
                mpv_render_context_free(renderer)
                self.renderer = nil
            }
        }
    }

    @MainActor
    func attach(_ view: NSView) {
        guard let context else { return }
        context.lock()
        if context.view !== view { context.view = view }
        context.update()
        let pixels = view.convertToBacking(view.bounds).size
        drawable.withLock {
            $0.width = Int32(pixels.width.rounded())
            $0.height = Int32(pixels.height.rounded())
            $0.revision &+= 1
        }
        context.unlock()
        wake.source.add(data: 1)
    }

    @MainActor
    func detach(_ view: NSView) {
        guard let context else { return }
        context.lock()
        if context.view === view {
            context.clearDrawable()
            context.view = nil
            drawable.withLock { $0 = Drawable() }
        }
        context.unlock()
    }

    private func draw() {
        guard let renderer, let context else { return }
        withCurrentContext(context) {
            let size = drawable.withLock { $0 }
            let flags = mpv_render_context_update(renderer)
            let needsFrame = flags & UInt64(MPV_RENDER_UPDATE_FRAME.rawValue) != 0
            guard needsFrame || size.revision != lastRevision else { return }
            lastRevision = size.revision
            guard size.width > 0, size.height > 0 else {
                if needsFrame { _ = frameflow_render(renderer, 0, 0, 1) }
                return
            }

            frameflow_clear_drawable()
            if frameflow_render(renderer, size.width, size.height, 0) >= 0,
               let drawableContext = context.cglContextObj,
               CGLFlushDrawable(drawableContext) == kCGLNoError {
                mpv_render_context_report_swap(renderer)
                if needsFrame { presented.withLock { $0 &+= 1 } }
            }
        }
    }

    private func withCurrentContext<T>(_ context: NSOpenGLContext, _ body: () throws -> T) rethrows -> T {
        context.lock()
        context.makeCurrentContext()
        defer {
            NSOpenGLContext.clearCurrentContext()
            context.unlock()
        }
        return try body()
    }
}

struct VideoSurfaceView: NSViewRepresentable {
    let surface: MPVVideoSurface
    var showsVideo = true

    func makeNSView(context: Context) -> VideoDrawableView {
        VideoDrawableView(surface: surface)
    }

    func updateNSView(_ view: VideoDrawableView, context: Context) {
        view.setVideoVisible(showsVideo)
    }

    static func dismantleNSView(_ view: VideoDrawableView, coordinator: ()) {
        view.surface.detach(view)
    }
}

final class VideoDrawableView: NSView {
    let surface: MPVVideoSurface
    private var showsVideo = false
    private var lastWindowFrame: CGRect?
    private var lastBackingSize: CGSize?

    init(surface: MPVVideoSurface) {
        self.surface = surface
        super.init(frame: .zero)
        wantsBestResolutionOpenGLSurface = true
    }

    func setVideoVisible(_ visible: Bool) {
        guard visible != showsVideo else { return }
        showsVideo = visible
        updateDrawable()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        lastWindowFrame = nil
        updateDrawable()
    }

    override func layout() {
        super.layout()
        updateDrawable()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawable()
    }

    private func updateDrawable() {
        guard window != nil, showsVideo else {
            if lastBackingSize != nil { surface.detach(self) }
            lastWindowFrame = nil
            lastBackingSize = nil
            return
        }

        let windowFrame = convert(bounds, to: nil)
        let backingSize = convertToBacking(bounds).size
        guard windowFrame != lastWindowFrame || backingSize != lastBackingSize else { return }
        lastWindowFrame = windowFrame
        lastBackingSize = backingSize
        surface.attach(self)
    }
}
