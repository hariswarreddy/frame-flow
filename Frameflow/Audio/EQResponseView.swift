import SwiftUI

struct EQResponseView: View {
    let settings: AudioEnhancements

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Canvas { context, size in
                let center = size.height / 2
                for fraction in [0.25, 0.5, 0.75] {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: size.height * fraction))
                    line.addLine(to: CGPoint(x: size.width, y: size.height * fraction))
                    context.stroke(line, with: .color(FrameflowTheme.border), lineWidth: 1)
                }

                let bands = settings.effectiveBands
                var curve = Path()
                for index in 0...128 {
                    let x = Double(index) / 128
                    let hz = 24 * pow(19_000 / 24, x)
                    let total = zip(AudioEnhancements.frequencies, bands).reduce(0.0) {
                        $0 + Self.peakingMagnitude(hertz: hz, band: Double($1.0), gain: $1.1)
                    }
                    let y = center * (1 - max(-1, min(1, total / 12)))
                    let point = CGPoint(x: x * size.width, y: y)
                    if index == 0 { curve.move(to: point) }
                    else { curve.addLine(to: point) }
                }
                context.stroke(curve, with: .color(FrameflowTheme.accent),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 82)
            .padding(.horizontal, 9)
            .background(FrameflowTheme.background, in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)

            Text("Estimated band response · 48 kHz")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // RBJ peaking biquad, with the same one-octave bandwidth as the FFmpeg bands.
    private static func peakingMagnitude(hertz: Double, band: Double, gain: Double) -> Double {
        guard gain != 0 else { return 0 }
        let amplitude = pow(10, gain / 40)
        let center = 2 * Double.pi * band / 48_000
        let alpha = sin(center) * sinh(log(2) / 2 * center / sin(center))
        let w = 2 * Double.pi * hertz / 48_000
        let a = -2 * cos(center)
        func power(_ b0: Double, _ b2: Double) -> Double {
            let real = b0 + a * cos(w) + b2 * cos(2 * w)
            let imag = a * sin(w) + b2 * sin(2 * w)
            return real * real + imag * imag
        }
        return 10 * log10(power(1 + alpha * amplitude, 1 - alpha * amplitude)
            / power(1 + alpha / amplitude, 1 - alpha / amplitude))
    }
}
