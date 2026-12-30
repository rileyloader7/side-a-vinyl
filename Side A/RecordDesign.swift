import SwiftUI

enum LabelDesign: String, CaseIterable, Identifiable {
    case sunset, orbit, studio, waves

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum VinylFinish: String, CaseIterable, Identifiable {
    case black, amber, jade, berry

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var swatch: Color {
        switch self {
        case .black: return Color(white: 0.12)
        case .amber: return Color(red: 0.99, green: 0.46, blue: 0.09)
        case .jade: return Color(red: 0.04, green: 0.75, blue: 0.56)
        case .berry: return Color(red: 0.91, green: 0.12, blue: 0.37)
        }
    }
}

struct VinylDisc: View {
    let finish: VinylFinish

    var body: some View {
        let grooves = Image("Platter").resizable().interpolation(.high)
        if finish == .black {
            grooves
        } else {
            // Isolate the screen blend so the tint lights the grooves, not the room.
            grooves
                .overlay {
                    GeometryReader { geometry in
                        let radius = min(geometry.size.width, geometry.size.height) * 0.4755
                        let dye = finish.swatch
                        Circle().fill(RadialGradient(stops: [
                            .init(color: dye.opacity(0.40), location: 0.33),
                            .init(color: dye.opacity(0.26), location: 0.48),
                            .init(color: dye.opacity(0.35), location: 0.87),
                            .init(color: dye.opacity(0.24), location: 0.98),
                            .init(color: dye.opacity(0.65), location: 1.00)
                        ], center: .center, startRadius: 0, endRadius: radius))
                        .blendMode(.screen)
                    }
                }
                .compositingGroup()
        }
    }
}

struct RecordLabel: View {
    let song: SpotifyTrack?
    let palette: PressingPalette
    let size: CGFloat
    let design: LabelDesign

    var body: some View {
        ZStack {
            switch design {
            case .sunset: sunset
            case .orbit: orbit
            case .studio: studio
            case .waves: waves
            }
            Image(decorative: "Paper").resizable().blendMode(.overlay).opacity(0.72)
            Circle().stroke(.black.opacity(0.25), lineWidth: 1)
            Circle().stroke(.white.opacity(0.37), lineWidth: 0.8).padding(size*0.024)
            Circle().stroke(.black.opacity(0.11), lineWidth: 1).padding(size*0.38)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .drawingGroup()
    }

    private var title: String { song?.title ?? "—" }
    private var artist: String { song?.artist ?? "" }

    private var sunset: some View {
        ZStack {
            palette.paper
            Circle().fill(palette.accent).frame(width: size*0.49).offset(y: size*0.08)
            ForEach(0..<5, id: \.self) { band in
                Rectangle().fill(palette.ink)
                    .frame(height: size*(0.007 + Double(band)*0.006))
                    .offset(y: size*(0.025 + Double(band)*0.036))
            }
            Rectangle().fill(palette.ink).frame(height: size*0.31).offset(y: size*0.344)
            Text(title)
                .font(.custom("Baskerville-BoldItalic", size: size*0.157))
                .tracking(-size*0.006).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(0.46)
                .frame(width: size*0.70).offset(y: -size*0.248)
            Text(artist.uppercased())
                .font(.system(size: size*0.059, weight: .bold))
                .tracking(size*0.008).foregroundStyle(palette.paper)
                .lineLimit(1).minimumScaleFactor(0.58)
                .frame(width: size*0.64).offset(y: size*0.297)
        }
    }

    private var orbit: some View {
        ZStack {
            palette.ink
            Circle().strokeBorder(palette.paper.opacity(0.7), lineWidth: size*0.006)
                .padding(size*0.059)
            Circle().strokeBorder(palette.accent, lineWidth: size*0.013)
                .padding(size*0.036)
            Circle().fill(palette.accent).frame(width: size*0.235)
            ZStack {
                Ellipse().stroke(palette.paper, lineWidth: size*0.011)
                    .frame(width: size*0.72, height: size*0.116)
                Ellipse().stroke(palette.paper.opacity(0.68), lineWidth: size*0.005)
                    .frame(width: size*0.80, height: size*0.17)
                Circle().fill(palette.paper).frame(width: size*0.056).offset(x: -size*0.283, y: size*0.035)
                Circle().fill(palette.accent).frame(width: size*0.04).offset(x: size*0.324, y: -size*0.05)
            }.rotationEffect(.degrees(-14))
            Text(title)
                .font(.system(size: size*0.13, weight: .semibold, design: .rounded))
                .tracking(-size*0.003).foregroundStyle(palette.paper)
                .lineLimit(1).minimumScaleFactor(0.48)
                .frame(width: size*0.61).offset(y: -size*0.235)
            Text(artist.uppercased())
                .font(.system(size: size*0.07, weight: .medium, design: .monospaced))
                .tracking(size*0.005).foregroundStyle(palette.paper)
                .lineLimit(1).minimumScaleFactor(0.56)
                .frame(width: size*0.61).offset(y: size*0.236)
            HStack(spacing: size*0.038) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(palette.accent).frame(width: size*0.023)
                }
            }.offset(y: size*0.324)
        }
    }

    private var studio: some View {
        ZStack {
            palette.accent
            Rectangle().fill(palette.paper).frame(height: size*0.24).offset(y: -size*0.233)
            Rectangle().fill(palette.ink).frame(height: size*0.24).offset(y: size*0.233)
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { index in
                    Circle().fill(index.isMultiple(of: 2) ? palette.ink : palette.paper)
                        .frame(width: size*0.20, height: size*0.20)
                }
            }
            Text(title.uppercased())
                .font(.system(size: size*0.165, weight: .black).width(.condensed))
                .tracking(-size*0.005).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(0.41)
                .frame(width: size*0.71).offset(y: -size*0.228)
            Text(artist)
                .font(.system(size: size*0.109, weight: .bold).width(.condensed))
                .tracking(-size*0.003).foregroundStyle(palette.paper)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: size*0.72).offset(y: size*0.225)
        }.rotationEffect(.degrees(-12))
    }

    private var waves: some View {
        ZStack {
            palette.paper
            WaveLines().stroke(palette.ink, lineWidth: size*0.006)
            WaveLines().stroke(palette.accent, lineWidth: size*0.006)
                .rotationEffect(.degrees(180))
            Text(title)
                .font(.system(size: size*0.142, weight: .medium, design: .serif))
                .tracking(-size*0.004).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(0.46)
                .frame(width: size*0.695).offset(y: -size*0.246)
            Text(artist)
                .font(.system(size: size*0.088, weight: .bold, design: .serif).italic())
                .foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(0.56)
                .frame(width: size*0.69).offset(y: size*0.254)
            Capsule().fill(palette.ink).frame(width: size*0.21, height: size*0.009)
                .offset(y: size*0.365)
        }
    }
}

/// Two mirrored sets of lines fan out from the spindle.
private struct WaveLines: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + rect.width*x, y: rect.minY + rect.height*y)
        }
        var result = Path()
        for line in 0..<7 {
            let t = CGFloat(line) / 6
            let y = 0.44 + 0.15*t
            result.move(to: point(0, y))
            result.addCurve(to: point(0.5, 0.497 - 0.103*t),
                            control1: point(0.18, 0.18 + 0.46*t),
                            control2: point(0.29, 0.7 - 0.17*t))
            result.addCurve(to: point(1, y - 0.053),
                            control1: point(0.68, 0.30 - 0.06*t),
                            control2: point(0.83, 0.55 + 0.08*t))
        }
        return result
    }
}
