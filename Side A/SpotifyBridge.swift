#if os(macOS)
import AppKit

enum SpotifyState: Equatable, Sendable {
    case notRunning, idle, denied, unavailable
    case track(SpotifyTrack)
}

/// Uses Spotify.app's public scripting dictionary. Targeting a running process
/// by PID keeps the turntable from launching or activating Spotify.
actor SpotifyBridge {
    private var cached: SpotifyTrack?

    private var player: SpotifyEvents? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client")
            .first(where: { $0.isFinishedLaunching && !$0.isTerminated }) else { return nil }
        return SpotifyEvents(target: .init(processIdentifier: app.processIdentifier))
    }

    func read() -> SpotifyState {
        guard let player else {
            cached = nil
            return .notRunning
        }
        do {
            cached = try player.snapshot(previous: cached)
            return cached.map(SpotifyState.track) ?? .idle
        } catch let error as NSError {
            return PlaybackFailure(error.code).state
        }
    }

    func setPlaying(_ playing: Bool) async throws {
        try Task.checkCancellation()
        guard let player else { throw PlaybackFailure(-600) }
        do {
            try player.setPlaying(playing)
        } catch let error as NSError {
            throw PlaybackFailure(error.code)
        }
    }
}

private struct PlaybackFailure: LocalizedError {
    let state: SpotifyState
    let errorDescription: String?

    init(_ status: Int) {
        switch status {
        case -1743, -1744, -10004:
            state = .denied
            errorDescription = "Allow Side A to control Spotify in System Settings → Privacy & Security → Automation."
        case -600, -609:
            state = .notRunning
            errorDescription = "Open the Spotify desktop app and try again."
        case -1728, -1719:
            state = .idle
            errorDescription = "Choose a song in Spotify first."
        default:
            state = .unavailable
            errorDescription = "Spotify didn’t respond. Try again in a moment."
        }
    }
}

private typealias Descriptor = NSAppleEventDescriptor

/// Four-character codes from Spotify.app/Contents/Resources/Spotify.sdef.
nonisolated private func code(_ value: String) -> OSType {
    value.utf8.reduce(0) { ($0 << 8) | OSType($1) }
}

nonisolated private struct SpotifyEvents {
    let target: Descriptor

    func setPlaying(_ playing: Bool) throws {
        // Explicit commands remain safe if playback changes between polls.
        _ = try request(code("spfy"), code(playing ? "Play" : "Paus"))
    }

    func snapshot(previous: SpotifyTrack?) throws -> SpotifyTrack? {
        let state = try get("pPlS").enumCodeValue
        guard state == code("kPSP") || state == code("kPSp") else { return nil }

        let track = try property("pTrk")
        let id = (try? get("ID  ", of: track).stringValue) ?? ""
        let requested = ProcessInfo.processInfo.systemUptime
        let position = max(0, try get("pPos").doubleValue)
        let timing = PositionTiming(requested: requested, received: ProcessInfo.processInfo.systemUptime)
        let playing = state == code("kPSP")
        if var item = previous, !id.isEmpty, id == item.id, item.artworkURL != nil {
            item.position = position
            item.isPlaying = playing
            return timing.estimate(item)
        }

        guard let title = try get("pnam", of: track).stringValue, !title.isEmpty else { return nil }
        let artist = (try? get("pArt", of: track).stringValue) ?? ""
        let album = (try? get("pAlb", of: track).stringValue) ?? ""
        let url = (try? get("aUrl", of: track).stringValue).flatMap(URL.init(string:))
        // Desktop exposes duration in milliseconds and player position in seconds.
        let duration = max(0, (try? get("pDur", of: track).doubleValue) ?? 0) / 1000
        let item = SpotifyTrack(
            id: id.isEmpty ? "\(title)\n\(artist)\n\(album)" : id,
            title: title, artist: artist, album: album,
            artworkURL: url?.scheme == "https" ? url : nil,
            position: position, duration: duration, isPlaying: playing
        )
        return timing.estimate(item)
    }

    private func get(_ name: String, of container: Descriptor = .null()) throws -> Descriptor {
        try request(AEEventClass(kAECoreSuite), AEEventID(kAEGetData), property(name, of: container))
    }

    private func property(_ name: String, of container: Descriptor = .null()) throws -> Descriptor {
        let record = Descriptor.record()
        record.setDescriptor(.init(typeCode: OSType(cProperty)), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(.init(enumCode: OSType(formPropertyID)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(.init(typeCode: code(name)), forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        guard let specifier = record.coerce(toDescriptorType: DescType(typeObjectSpecifier)) else {
            throw CocoaError(.coderInvalidValue)
        }
        return specifier
    }

    private func request(_ suite: AEEventClass, _ eventID: AEEventID, _ object: Descriptor? = nil) throws -> Descriptor {
        let event = Descriptor(eventClass: suite, eventID: eventID, targetDescriptor: target,
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let object { event.setParam(object, forKeyword: AEKeyword(keyDirectObject)) }
        let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 2)
        if let number = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, number != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(number))
        }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) ?? .null()
    }
}
#endif
