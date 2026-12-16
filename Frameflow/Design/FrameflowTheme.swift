import AppKit
import SwiftUI

enum FrameflowTheme {
    static let background = Color(red: 0.044, green: 0.045, blue: 0.049)
    static let surface = Color(red: 0.091, green: 0.093, blue: 0.103)
    static let raised = Color(red: 0.128, green: 0.130, blue: 0.141)
    static let accent = Color(nsColor: .systemBlue)
    static let border = Color.white.opacity(0.10)

    static let small: CGFloat = 8
    static let medium: CGFloat = 16
    static let large: CGFloat = 24
    static let margin: CGFloat = 32
    static let corner: CGFloat = 14
}

struct FrameflowMark: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 32
            let x = (size.width - 32 * scale) / 2
            let y = (size.height - 32 * scale) / 2
            func point(_ px: CGFloat, _ py: CGFloat) -> CGPoint {
                CGPoint(x: x + px * scale, y: y + py * scale)
            }

            var corners = Path()
            corners.move(to: point(13, 5))
            corners.addLine(to: point(5, 5))
            corners.addLine(to: point(5, 27))
            corners.addLine(to: point(13, 27))
            corners.move(to: point(23, 5))
            corners.addLine(to: point(27, 5))
            corners.addLine(to: point(27, 10))
            corners.move(to: point(27, 22))
            corners.addLine(to: point(27, 27))
            corners.addLine(to: point(23, 27))
            context.stroke(corners, with: .color(FrameflowTheme.accent), style: StrokeStyle(
                lineWidth: 1.7 * scale, lineCap: .round, lineJoin: .round
            ))

            var play = Path()
            play.move(to: point(13, 10))
            play.addLine(to: point(23, 16))
            play.addLine(to: point(13, 22))
            play.closeSubpath()
            context.fill(play, with: .color(FrameflowTheme.accent))
        }
        .accessibilityHidden(true)
    }
}
