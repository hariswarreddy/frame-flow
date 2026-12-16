import AppKit

@MainActor
enum MediaPicker {
    enum Kind {
        case files
        case folder
    }

    static func open(_ kind: Kind, completion: @escaping ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = kind == .files
        panel.canChooseDirectories = kind == .folder
        panel.allowsMultipleSelection = kind == .files
        panel.canCreateDirectories = false
        panel.prompt = "Open"
        if kind == .files {
            panel.allowedContentTypes = MediaFormat.pickerTypes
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
