import SwiftUI

/// Soft pools of colour from the sleeve drift behind the turntable. The
/// playhead drives the light as well as the words, so both rest on pause.
struct LyricLight: View {
    let palette: PressingPalette
    let song: SpotifyTrack
    let sample: Date
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reducedMotion || !song.isPlaying || phase == .background)) { tick in
            let t = reducedMotion ? 0 : song.elapsed(since: sample, at: tick.date)
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                let span = max(size.width, size.height)
                func wash(_ color: Color, _ x: Double, _ y: Double, _ radius: Double) {
                    let center = CGPoint(x: size.width * x, y: size.height * y)
                    context.fill(Path(rect), with: .radialGradient(
                        Gradient(colors: [color, color.opacity(0.46), color.opacity(0)]),
                        center: center, startRadius: 0, endRadius: span * radius
                    ))
                }
                context.fill(Path(rect), with: .color(.black.opacity(0.26)))
                wash(palette.shade.opacity(0.87), 0.85 + 0.24 * cos(t * 0.139), 0.41 + 0.31 * sin(t * 0.164), 0.72)
                wash(palette.accent.opacity(0.52), 0.18 + 0.23 * sin(t * 0.16), 0.19 + 0.30 * cos(t * 0.13), 0.62)
                wash(palette.light.opacity(0.39), 0.43 + 0.33 * cos(t * 0.17), 1.14 + 0.21 * sin(t * 0.18), 0.56)
                let start = size.width > size.height ? CGPoint(x: size.width * 0.35, y: 0) : CGPoint(x: 0, y: size.height * 0.25)
                let end = size.width > size.height ? CGPoint(x: size.width * 0.76, y: 0) : CGPoint(x: 0, y: size.height * 0.68)
                context.fill(Path(rect), with: .linearGradient(
                    Gradient(colors: [.clear, .black.opacity(0.28)]), startPoint: start, endPoint: end
                ))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
