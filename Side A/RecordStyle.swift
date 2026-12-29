import SwiftUI

enum RecordSpeed {
    /// Aim for twelve turns per song. This affects only the animation.
    static func rpm(duration: Double, tempo: Double?) -> Double {
        let desired = tempo.map { $0 / 32 } ?? (duration > 0 ? 720 / duration : 3.5)
        return min(5, max(2, desired))
    }
}

struct BeatCounter {
    private var taps = [TimeInterval]()
    var count: Int { taps.count }
    mutating func add(_ time: TimeInterval) -> Double? {
        if let last = taps.last {
            if time - last > 1.6 { taps.removeAll() }
            else if time - last < 0.22 { return nil }
        }
        taps.append(time)
        taps = Array(taps.suffix(9))
        guard taps.count >= 4 else { return nil }
        let intervals = zip(taps.dropFirst(), taps).map { $0 - $1 }.sorted()
        let median = (intervals[intervals.count/2] + intervals[(intervals.count-1)/2])/2
        return (60 / median).rounded()
    }
}

struct SpeedView: View {
    @ObservedObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @State private var beats = BeatCounter()

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Record speed").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.bordered)
            }
            Text(String(format: "%.2f RPM", player.rpm))
                .font(.system(size: 36, weight: .medium, design: .rounded)).monospacedDigit()
            Text(player.tapTempo.map { String(format: "Tapped tempo %.0f BPM · One turn every 32 beats, limited to 2–5 RPM.", $0) }
                 ?? "Auto aims for 12 turns per song, from 2 to 5 RPM. Tap along to the beat four times to set a speed for this song.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button {
                if let bpm = beats.add(ProcessInfo.processInfo.systemUptime) { player.tapTempo = bpm }
            } label: {
                Label((1...3).contains(beats.count) ? "Tap · \(beats.count) of 4" : "Tap the beat", systemImage: "metronome")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                    .foregroundStyle(.black).background(Color.warmWhite, in: Capsule())
            }.buttonStyle(.plain)
            Button("Use automatic speed") {
                player.tapTempo = nil
                beats = BeatCounter()
            }.disabled(player.tapTempo == nil && beats.count == 0)
            Text("Only the record moves faster or slower.").foregroundStyle(.secondary).font(.footnote)
        }
        .padding(26).frame(maxWidth: 435)
        .onChange(of: player.track?.id) { _, _ in beats = BeatCounter() }
        #if os(macOS)
        .frame(width: 410)
        #else
        .presentationDetents([.height(440), .large])
        #endif
    }
}

/// A pressed label and ambient light built from a few color swatches.
/// Spotify's original cover is always shown separately and unmodified.
struct PressingPalette {
    let paper: Color
    let ink: Color
    let accent: Color
    let light: Color
    let shade: Color

    static let preview = Self(paper: Color(red: 1, green: 0.86, blue: 0.61),
        ink: Color(red: 0.075, green: 0.185, blue: 0.18), accent: .signal,
        light: Color(red: 0.97, green: 0.46, blue: 0.23), shade: Color(red: 0.05, green: 0.27, blue: 0.28))
    static let neutral = Self(paper: .warmWhite, ink: Color(white: 0.12), accent: .gray,
        light: Color(white: 0.55), shade: Color(white: 0.21))

    static func pick(from image: CGImage) -> Self {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard rendered else { return .neutral }
        var weights = [Double](repeating: 0, count: 36)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i])/255, g = Double(pixels[i+1])/255, b = Double(pixels[i+2])/255
            let high = max(r,g,b), d = high - min(r,g,b)
            guard d > 0.09, high > 0.16 else { continue }
            let h = high == r ? (g-b)/d : high == g ? 2+(b-r)/d : 4+(r-g)/d
            let bin = (Int((h*6).rounded())+36)%36
            weights[bin] += d * d
        }
        guard let main = weights.indices.max(by: { weights[$0] < weights[$1] }), weights[main] > 1 else { return .neutral }
        let candidates = weights.indices.filter { abs($0-main) > 5 && abs($0-main) < 31 }
        let secondary = candidates.max(by: { weights[$0] < weights[$1] }) ?? main
        let tone = Double(main) / 36
        let shade = weights[secondary] > 1 ? Double(secondary)/36 : tone
        return Self(paper: Color(hue: tone, saturation: 0.24, brightness: 0.98),
                    ink: Color(hue: shade, saturation: 0.62, brightness: 0.20),
                    accent: Color(hue: tone, saturation: 0.84, brightness: 0.96),
                    light: Color(hue: tone, saturation: 0.69, brightness: 0.93),
                    shade: Color(hue: shade, saturation: 0.7, brightness: 0.43))
    }
}

struct RoomLight: View {
    let palette: PressingPalette
    var body: some View {
        GeometryReader { geo in
            let size = max(geo.size.width,geo.size.height)
            ZStack {
                Color(red: 0.045, green: 0.039, blue: 0.052)
                RadialGradient(colors: [palette.shade.opacity(0.92),.clear],
                    center: UnitPoint(x: 0.98, y: 0.7), startRadius: 0, endRadius: size*0.83)
                RadialGradient(colors: [palette.light.opacity(0.88), palette.light.opacity(0.43), .clear],
                    center: UnitPoint(x: 0.14, y: -0.12), startRadius: 0, endRadius: size*0.91)
                LinearGradient(colors: [.clear, .black.opacity(0.14), .black.opacity(0.47)],
                               startPoint: .top, endPoint: .bottom)
                Image(decorative: "Paper").resizable().blendMode(.overlay).opacity(0.45)
            }
        }.ignoresSafeArea()
    }
}
