import AppKit
import UniformTypeIdentifiers

@MainActor
enum MediaPicker {
    enum Kind {
        case files
        case folder
        case subtitles
    }

    static func open(_ kind: Kind, completion: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = kind != .folder
        panel.canChooseDirectories = kind == .folder
        panel.allowsMultipleSelection = kind == .files
        panel.canCreateDirectories = false
        panel.prompt = "Open"
        if kind == .files {
            panel.allowedContentTypes = MediaFormat.pickerTypes
        } else if kind == .subtitles {
            panel.allowedContentTypes = ["srt", "vtt", "ass", "ssa", "sub", "sup", "smi", "ttml"]
                .compactMap { UTType(filenameExtension: $0) }
        }

        if let window = NSApp.keyWindow, window.attachedSheet == nil {
            panel.beginSheetModal(for: window) { response in
                if response == .OK { completion(panel.urls) }
            }
        } else if NSApp.modalWindow == nil {
            panel.begin { response in
                if response == .OK { completion(panel.urls) }
            }
        }
    }
}
