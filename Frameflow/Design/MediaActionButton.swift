import SwiftUI

struct MediaActionButton: View {
    let title: String
    let image: String
    let primary: Bool
    let action: () -> Void

    var body: some View {
        if primary {
            button
                .buttonStyle(.borderedProminent)
                .tint(FrameflowTheme.accent)
                .foregroundStyle(.black)
        } else {
            button
                .buttonStyle(.bordered)
                .tint(.white)
        }
    }

    private var button: some View {
        Button(action: action) {
            Label(title, systemImage: image)
                .padding(.horizontal, FrameflowTheme.small)
        }
        .controlSize(.large)
        .help(title)
    }
}
