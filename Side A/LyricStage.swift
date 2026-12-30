import SwiftUI

/// A fixed viewport for the current phrase and a few neighbours. There is no
/// scroll offset, gesture recogniser or long list to compete with playback.
struct LyricStage: View {
    let sequence: LyricSequence
    let song: SpotifyTrack
    let sample: Date
    var monitor = false
    private var timing = LyricTiming()
    @AppStorage("lyricSize") private var typeSize: LyricSize = .regular
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .title) private var typeScale: CGFloat = 1

    var body: some View {
        GeometryReader { area in
            let width = area.size.width
            let height = area.size.height
            let base = min(44, max(20, min(width * 0.086, height * 0.137)))
            let size = base * min(1.25, typeScale) * (monitor ? 0.85 : typeSize.scale)
            let paused = !song.isPlaying || phase == .background
            TimelineView(.animation(minimumInterval: reducedMotion ? 0.12 : 1 / 60, paused: paused)) { tick in
                let position = song.elapsed(since: sample, at: tick.date)
                let elapsed = LyricTiming.adjusted(position, offset: timing.offset, duration: song.duration)
                let frame = LyricMotion(sequence, at: elapsed, reducedMotion: reducedMotion)
                Phrases(sequence: sequence, frame: frame, size: size, height: height,
                        accessible: contrast == .increased, reducedMotion: reducedMotion)
                    .equatable()
            }
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(0.44), location: 0.10),
                .init(color: .black, location: 0.265),
                .init(color: .black, location: 0.74),
                .init(color: .black.opacity(0.52), location: 0.90),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom))
        }
        .allowsHitTesting(false)
    }
}

/// Skip all text layout and filters during the still portion of a phrase.
/// The parent is keyed by the sheet ID, so the sequence stays constant.
private struct Phrases: View, Equatable {
    let sequence: LyricSequence
    let frame: LyricMotion
    let size: CGFloat
    let height: CGFloat
    let accessible: Bool
    let reducedMotion: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.frame == b.frame && a.size == b.size && a.height == b.height &&
            a.accessible == b.accessible && a.reducedMotion == b.reducedMotion
    }

    var body: some View {
        let first = max(0, frame.target - 5)
        let end = min(sequence.cues.count, frame.target + 6)
        PhraseLayout(target: frame.target - first, motion: frame, spacing: size * 0.64) {
            ForEach(first..<end, id: \.self) { index in
                phrase(sequence.cues[index].text, relativeRow: index - frame.target)
            }
        }
        .padding(.horizontal, 3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lyrics")
        .accessibilityValue(spokenLine)
    }

    private var spokenLine: String {
        let index = frame.focus < 0.5 ? max(0, frame.target - 1) : frame.target
        let words = sequence.cues[index].text
        return words.isEmpty ? "Instrumental passage" : words
    }

    private func phrase(_ text: String, relativeRow row: Int) -> some View {
        let distance = Double(row) + 1 - frame.focus
        let magnitude = abs(distance)
        let focus = max(0, 1 - magnitude)
        let edge = max(0, min(1, magnitude - 1))
        let secondary = accessible ? 0.72 : (distance < 0 ? 0.43 : 0.55)
        let opacity = secondary + (1 - secondary) * focus - edge * 0.13
        let blur = accessible || reducedMotion ? 0 : min(1.85, magnitude * magnitude * 0.49)
        let scale = reducedMotion ? 1 : 0.928 + 0.072 * focus
        return Group {
            if text.isEmpty {
                HStack(spacing: size * 0.18) {
                    ForEach(0..<3, id: \.self) { dot in
                        let pulse = (1 + cos(frame.gapTime * 3.5 - Double(dot) * 1.04)) / 2
                        Circle().frame(width: size * 0.31, height: size * 0.31)
                            .scaleEffect(reducedMotion ? 1 : 0.78 + pulse * 0.22)
                            .opacity(reducedMotion ? 1 : 0.4 + pulse * 0.6)
                    }
                }.frame(height: size * 1.1)
            } else {
                Text(verbatim: text)
                    .font(.system(size: size, weight: .bold))
                    .tracking(-size * 0.028)
                    .lineSpacing(size * 0.037)
                    .lineLimit(max(3, min(6, Int(height * 0.55 / size))))
                    .minimumScaleFactor(0.46)
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .scaleEffect(scale, anchor: .leading)
        .shadow(color: Color.white.opacity(focus * 0.14), radius: size * 0.42)
        .blur(radius: blur)
        .opacity(opacity)
    }
}

/// Measure natural line breaks before moving the group. The middle of the
/// active verse has the same resting place for one line or several.
private struct PhraseLayout: Layout {
    let target: Int
    let motion: LyricMotion
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.indices.contains(target) else { return }
        let width = ProposedViewSize(width: bounds.width, height: nil)
        let heights = subviews.map { $0.sizeThatFits(width).height }
        let step = target == 0 ? 0 : (heights[target - 1] + heights[target]) * 0.5 + spacing
        let preceding = heights.prefix(target).reduce(0, +) + CGFloat(target) * spacing
        var top = bounds.midY - heights[target] / 2 - preceding
        for index in subviews.indices {
            let remaining = 1 - motion.lift(relativeRow: index - target)
            subviews[index].place(at: CGPoint(x: bounds.minX, y: top + step * remaining),
                                  anchor: .topLeading, proposal: width)
            top += heights[index] + spacing
        }
    }
}
