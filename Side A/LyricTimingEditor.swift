import SwiftUI

struct LyricTimingEditor: View {
    private var timing = LyricTiming()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Lyric timing").font(.headline)
                Spacer(minLength: 8)
                Text(timing.summary)
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            Picker("Timing profile", selection: timing.$profile) {
                ForEach(LyricTiming.Profile.allCases, id: \.self) { profile in
                    Text(profile.rawValue).tag(profile)
                }
            }
            .labelsHidden().pickerStyle(.segmented)
            Text("Choose a profile when you switch speakers. If lyrics appear late, tap Earlier. Each tap shifts the words by 0.1 s.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)

            // On a timeline, moving left means earlier, which advances the lyric clock.
            Slider(value: Binding(get: { -timing.offset }, set: { timing.offset = -$0 }),
                   in: LyricTiming.range, step: LyricTiming.step) {
                Text("Lyric timing")
            } minimumValueLabel: {
                Text("5 s earlier")
            } maximumValueLabel: {
                Text("5 s later")
            }
            .labelsHidden()
            .font(.caption).foregroundStyle(.white.opacity(0.75))
            .accessibilityValue(timing.summary)

            HStack(spacing: 8) {
                nudge(earlier: true)
                Button(action: timing.reset) {
                    Text("Reset").frame(minWidth: 66, minHeight: 44).contentShape(Rectangle())
                }
                .disabled(timing.offset == 0)
                .accessibilityLabel("Reset \(timing.profile.rawValue) timing to zero")
                .help("Reset this profile to zero")
                nudge(earlier: false)
            }
            .font(.subheadline.weight(.medium)).buttonStyle(.plain)
            if timing.profile == .sonos {
                Button {
                    timing.offset = LyricTiming.Profile.sonos.initialOffset
                } label: {
                    Text("Restore Sonos default (0.5 s earlier)")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).font(.subheadline)
                .disabled(timing.offset == LyricTiming.Profile.sonos.initialOffset)
            }
        }
    }

    private func nudge(earlier: Bool) -> some View {
        let title = earlier ? "Earlier" : "Later"
        return Button(action: earlier ? timing.earlier : timing.later) {
            HStack(spacing: 5) {
                if earlier { Image(systemName: "arrow.backward") }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                if !earlier { Image(systemName: "arrow.forward") }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonRepeatBehavior(.enabled)
        .disabled(earlier ? timing.offset >= LyricTiming.range.upperBound : timing.offset <= LyricTiming.range.lowerBound)
        .accessibilityLabel("\(title) by 0.1 seconds")
        .accessibilityValue(timing.summary)
        .help("Show lyrics 0.1 seconds \(title.lowercased())")
    }
}
