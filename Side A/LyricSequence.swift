import Foundation

/// One screenful at a time. An empty cue is a rest between lines.
struct LyricSequence {
    struct Cue {
        let start: TimeInterval
        let text: String
    }

    let cues: [Cue]
    let estimated: Bool

    init(sheet: LyricSheet, duration: TimeInterval) {
        estimated = !sheet.timed
        let end = duration.isFinite && duration > 0 ? duration : nil
        var result: [Cue] = []
        if sheet.timed {
            // LyricSheet already sorts timestamps and applies the file's offset.
            var remaining = sheet.lines[...]
            if let first = remaining.first, first.time > 0 {
                result.append(Cue(start: 0, text: ""))
            }
            while let first = remaining.first {
                let group = remaining.prefix { $0.time == first.time }
                remaining = remaining.dropFirst(group.count)
                var seen = Set<String>()
                let text = group.map(\.text).filter { !Self.isRest($0) && seen.insert($0).inserted }
                    .joined(separator: "\n")
                if text.isEmpty {
                    if result.last?.text != "" { result.append(Cue(start: first.time, text: "")) }
                } else {
                    let next = remaining.first?.time ?? end
                    if let next, next <= first.time {
                        // A last timestamp can coincide with a rounded track duration.
                        result.append(Cue(start: first.time, text: text))
                    } else {
                        result += Self.pace(Self.split(text, timed: true), start: first.time, end: next)
                    }
                }
            }
        } else {
            let pieces = sheet.lines.flatMap { $0.text.split(whereSeparator: \.isNewline) }
                .flatMap { Self.split(String($0), timed: false) }
            result = Self.pace(pieces, start: 0, end: end)
        }
        cues = result.isEmpty ? [Cue(start: 0, text: "")] : result
    }

    /// Find the most recent cue without depending on the previous playback position.
    func index(at elapsed: TimeInterval) -> Int {
        var low = 0, high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= elapsed { low = mid + 1 }
            else { high = mid }
        }
        return max(0, low - 1)
    }

    private static let markers = CharacterSet(charactersIn: "♪♫♬🎵🎶…•·. ").union(.whitespacesAndNewlines)

    private static func isRest(_ text: String) -> Bool {
        if text.trimmingCharacters(in: markers).isEmpty { return true }
        switch text.lowercased() {
        case "[instrumental]", "(instrumental)", "[instrumental break]", "[music]", "[interlude]": return true
        default: return false
        }
    }

    private static func pace(_ lines: [String], start: TimeInterval, end: TimeInterval?) -> [Cue] {
        guard lines.count > 1 else { return lines.map { Cue(start: start, text: $0) } }
        // Give short phrases a minimum share. Without a duration, allow four seconds per line.
        let weights = lines.map { Double(max(12, $0.count)) }
        let span = end.map { $0 - start } ?? 4 * Double(lines.count)
        let total = weights.reduce(0, +)
        var elapsedWeight = 0.0
        return zip(lines, weights).map { line, weight in
            defer { elapsedWeight += weight }
            return Cue(start: start + span * (elapsedWeight / total), text: line)
        }
    }

    /// Keep ordinary timed lines intact. Balance long passages at word boundaries
    /// and fall back to whole graphemes for scripts without spaces.
    private static func split(_ text: String, timed: Bool) -> [String] {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return [] }
        var count = line.count
        if count <= (timed ? 55 : 32) { return [line] }
        let wide = line.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]"#, options: .regularExpression) != nil
        let limit = timed ? (wide ? 55 : 96) : (wide ? 32 : 60)
        var rest = line[...]
        var pieces: [String] = []
        while count > limit {
            let pieceCount = (count + limit - 1) / limit
            let prefix = rest.prefix(min(limit, count / pieceCount + 8))
            let cut = prefix.lastIndex(where: \.isWhitespace)
                ?? rest.prefix(limit + 1).firstIndex(where: \.isWhitespace) ?? prefix.endIndex
            let piece = rest[..<cut]
            pieces.append(piece.trimmingCharacters(in: .whitespacesAndNewlines))
            rest = rest[cut...]
            count -= piece.count
            while rest.first?.isWhitespace == true { rest = rest.dropFirst(); count -= 1 }
        }
        if !rest.isEmpty { pieces.append(String(rest)) }
        return pieces
    }
}
