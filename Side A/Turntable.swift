import SwiftUI

struct Turntable: View {
    @ObservedObject var player: Player
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var phase
    @AppStorage("vinylFinish") private var finish: VinylFinish = .black
    @AppStorage("labelDesign") private var design: LabelDesign = .sunset

    private struct Grip {
        let id: String?
        let initial: Double
        let onArm: Bool
        var angle: Double?
    }
    @GestureState private var grip: Grip?
    private var dragging: Double? { grip?.id == player.track?.id ? grip?.angle : nil }

    var body: some View {
        GeometryReader { area in
            let size = min(area.size.width, area.size.height / 0.92)
            let p = size / 1000
            let active = player.playing && !reducedMotion && phase != .background
            ZStack {
                VinylDisc(finish: finish)
                    .frame(width: 866*p, height: 866*p)
                    .clipShape(Circle().scale(0.951))
                    .shadow(color: .black.opacity(0.95), radius: 5*p, y: 7*p)
                    .shadow(color: .black.opacity(0.73), radius: 31*p, x: 2*p, y: 36*p)
                    .overlay {
                        RotaryLabel(speed: active ? player.rpm : 0,
                                    track: player.track, palette: player.palette, design: design)
                            .frame(width: 824*p, height: 824*p)
                    }
                    .overlay {
                        Image("Spindle").resizable().frame(width: 21*p, height: 21*p)
                            .shadow(color: .black.opacity(0.84), radius: 2*p, x: 2*p, y: 3*p)
                    }
                    .position(x: Tonearm.record.x*p, y: Tonearm.record.y*p)
                Image("Cradle").resizable().frame(width: 79*p, height: 79*p)
                    .shadow(color: .black.opacity(0.7), radius: 6*p, y: 7*p)
                    .position(x: 916*p, y: 671*p)
                Image("Mount").resizable().frame(width: 160*p, height: 160*p)
                    .shadow(color: .black.opacity(0.73), radius: 9*p, x: 1*p, y: 9*p)
                    .position(x: Tonearm.pivot.x*p, y: Tonearm.pivot.y*p)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let angle = dragging ?? armAngle(at: context.date)
                    Image("Arm").resizable().interpolation(.high)
                        .frame(width: 250*p, height: 750*p)
                        .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 160/750))
                        .shadow(color: .black.opacity(0.5), radius: 3*p, x: 3*p, y: 4*p)
                        .shadow(color: .black.opacity(0.78), radius: dragging == nil ? 9*p : 16*p,
                                x: 11*p, y: dragging == nil ? 17*p : 33*p)
                        .animation(reducedMotion || dragging != nil ? nil : .easeInOut(duration: 0.55), value: angle)
                        .position(x: Tonearm.pivot.x*p, y: 427*p)
                }
                if let dragging {
                    Text(Tonearm.overRecord(dragging) ? "Play" : "Pause")
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .position(x: 887*p, y: 887*p)
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .gesture(armGesture(p: p))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tonearm")
            .accessibilityValue(player.playing ? "On record" : "At rest")
            .accessibilityHint(player.playing ? "Pause playback" : "Start playback")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { player.setPlaying(!player.playing) }
            .frame(width: area.size.width, height: area.size.height)
        }
    }

    private func armAngle(at date: Date) -> Double {
        guard let track = player.track, track.isPlaying else { return Tonearm.rest }
        let progress = track.duration > 0 ? track.elapsed(since: player.sample, at: date)/track.duration : 0
        return Tonearm.playbackAngle(progress)
    }

    private func armGesture(p: CGFloat) -> some Gesture {
        func units(_ location: CGPoint) -> CGPoint { CGPoint(x: location.x/p, y: location.y/p) }
        // Keep the original grip even if a playback tick moves the needle.
        func begin(_ gesture: DragGesture.Value) -> Grip {
            let initial = armAngle(at: .now)
            let hit = player.canControl && Tonearm.hit(units(gesture.startLocation), angle: initial, tolerance: 25/p)
            return Grip(id: player.track?.id, initial: initial, onArm: hit)
        }
        func angle(_ gesture: DragGesture.Value, _ start: Grip) -> Double? {
            guard start.onArm, hypot(gesture.translation.width, gesture.translation.height) > 3 else { return nil }
            return Tonearm.drag(from: units(gesture.startLocation), to: units(gesture.location), angle: start.initial)
        }
        return DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($grip) { gesture, value, _ in
                var start = value ?? begin(gesture)
                start.angle = angle(gesture, start)
                value = start
            }
            .onEnded { gesture in
                let start = grip ?? begin(gesture)
                guard start.id == player.track?.id else { return }
                if let dropped = angle(gesture, start) {
                    player.setPlaying(Tonearm.overRecord(dropped))
                } else if hypot(gesture.translation.width, gesture.translation.height) <= 3 {
                    let touch = units(gesture.startLocation)
                    if start.onArm || hypot(touch.x-Tonearm.record.x, touch.y-Tonearm.record.y) < 412 {
                        player.setPlaying(!player.playing)
                    }
                }
            }
    }
}

/// The light on the grooves stays fixed. Preserve phase across speed changes
/// and stops so a pause never rewinds the paper label.
private struct RotaryLabel: View {
    let speed: Double
    let track: SpotifyTrack?
    let palette: PressingPalette
    let design: LabelDesign
    @State private var start = Date.now
    @State private var offset: Double = 0

    private func degrees(_ date: Date, at rpm: Double) -> Double {
        (offset + 6*rpm*date.timeIntervalSince(start)).truncatingRemainder(dividingBy: 360)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1/40, paused: speed == 0)) { clock in
            ZStack {
                GrooveMarks().stroke(.white.opacity(0.13), lineWidth: 0.55)
                GeometryReader { g in
                    RecordLabel(song: track, palette: palette, size: g.size.width*0.352, design: design)
                        .position(x: g.size.width/2, y: g.size.height/2)
                }
            }
            .rotationEffect(.degrees(degrees(clock.date, at: speed)))
            .allowsHitTesting(false)
        }
        .onChange(of: speed) { previous, _ in
            let now = Date.now
            offset = degrees(now, at: previous)
            start = now
        }
    }
}

private struct GrooveMarks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        for (r, start, end) in [(0.362, 54.0, 88.0), (0.383, 180, 214), (0.519, 209, 226),
                                (0.651, 12, 33), (0.868, 96, 119), (0.93, 271, 280)] {
            path.move(to: CGPoint(x: rect.midX + cos(start * .pi / 180) * rect.width * r/2,
                                  y: rect.midY + sin(start * .pi / 180) * rect.height * r/2))
            path.addArc(center: center, radius: rect.width*r/2, startAngle: .degrees(start),
                        endAngle: .degrees(end), clockwise: false)
        }
        return path
    }
}
