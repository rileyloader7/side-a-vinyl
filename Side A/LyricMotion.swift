import Foundation

/// Derive each frame from the playhead. A seek can jump directly to a new
/// group of lines, and a paused record holds a single frame.
struct LyricMotion: Equatable {
    let target: Int
    let travel: Double
    let focus: Double
    let gapTime: TimeInterval

    init(_ sequence: LyricSequence, at elapsed: TimeInterval, reducedMotion: Bool) {
        let cues = sequence.cues
        let current = sequence.index(at: elapsed)
        var next = current
        // Leave air between fast lines. Adjacent transitions never overlap.
        if !reducedMotion, current + 1 < cues.count {
            let span = cues[current + 1].start - cues[current].start
            let lead = min(0.16, span * 0.2)
            if elapsed >= cues[current + 1].start - lead { next += 1 }
        }
        target = next
        gapTime = cues[current].text.isEmpty && !reducedMotion ? max(0, elapsed - cues[current].start) : 0
        guard next > 0, !reducedMotion else {
            travel = 1
            focus = 1
            return
        }
        let start = cues[next].start
        let lead = min(0.16, (start - cues[next - 1].start) * 0.2)
        let tail = next + 1 < cues.count ? min(0.65, (cues[next + 1].start - start) * 0.68) : 0.65
        travel = min(1, max(0, (elapsed - start + lead) / max(0.001, lead + tail)))
        // The new line catches the light before the words settle into place.
        let x = min(1, travel * 1.67)
        focus = x * x * (3 - 2 * x)
    }

    /// Let the previous line lift first. Each successive line follows it a
    /// little later without a spring overshoot or independent animation timers.
    func lift(relativeRow: Int) -> Double {
        let delay = Double(min(5, max(0, relativeRow + 1))) * 0.046
        let x = max(0, travel - delay) / (1 - delay)
        let remaining = 1 - x
        return 1 - remaining * remaining * remaining * remaining * (1 + 4 * x)
    }
}
