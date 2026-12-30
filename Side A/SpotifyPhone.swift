#if os(iOS)
import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// Spotify streams the song. Side A reads its status and can pause or resume it.
@MainActor
final class SpotifyPhone {
    private let session = URLSession(configuration: .ephemeral)
    private var credentials = SpotifyKeychain.load()
    private var browser: SpotifyBrowser?
    private var inFlight: Task<SpotifyTrack?, Error>?
    private var control: Task<Void, Error>?
    private var controlID = UUID()
    private var playback: SpotifyWire.Playback?
    private var sample: SpotifyWire.Playback?

    // A poll is provisional until Player has ruled out an out-of-date
    // response. Keep restrictions and controls aligned with the accepted state.
    func commitSample() { playback = sample }
    private var generation = UUID()
    private var retryAt = Date.distantPast
    private var rateLimitCount = 0
    private var waitForReturn = false

    var connected: Bool { credentials != nil }
    var clientID: String {
        credentials?.clientID ?? UserDefaults.standard.string(forKey: "Spotify.clientID") ?? ""
    }

    /// Only retry an exhausted quota after the user returns and Retry-After has passed.
    func resume() {
        if retryAt <= Date.now {
            waitForReturn = false
            rateLimitCount = 0
        }
    }

    func connect(clientID enteredID: String) async throws {
        guard control == nil else { throw SpotifyIssue.busy }
        try await authorize(clientID: enteredID)
    }

    private func authorize(clientID enteredID: String) async throws {
        let id = enteredID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.count == 32, id.allSatisfy(\.isHexDigit) else { throw SpotifyIssue.client }
        guard browser == nil else { throw SpotifyIssue.inProgress }
        let login = try SpotifyBrowser.active()
        browser = login
        defer { if browser === login { browser = nil } }

        let verifier = try SpotifyWire.nonce()
        let state = try SpotifyWire.nonce()
        let url = try SpotifyWire.authorizationURL(id: id, state: state, verifier: verifier)
        let callback = try await login.open(url)
        try Task.checkCancellation()
        guard browser === login else { throw CancellationError() }
        let code = try SpotifyWire.authorizationCode(in: callback, state: state)
        let fresh = try await exchange(id: id, parameters: [
            "grant_type": "authorization_code", "code": code,
            "redirect_uri": SpotifyWire.redirectURI, "code_verifier": verifier
        ])
        try Task.checkCancellation()
        guard browser === login else { throw CancellationError() }
        guard fresh.controlsPlayback else { throw SpotifyIssue.permission }
        try SpotifyKeychain.save(fresh)
        invalidateRead()
        credentials = fresh
        UserDefaults.standard.set(id, forKey: "Spotify.clientID")
        resume()
    }

    func disconnect() {
        controlID = UUID()
        control?.cancel()
        control = nil
        browser?.cancel()
        browser = nil
        invalidateRead()
        credentials = nil
        SpotifyKeychain.remove()
    }

    private func invalidateRead() {
        generation = UUID()
        inFlight?.cancel()
        inFlight = nil
        playback = nil
        sample = nil
    }

    func canSetPlaying(_ playing: Bool) -> Bool {
        guard connected, let playback, control == nil, browser == nil,
              !waitForReturn, retryAt <= .now else { return false }
        return playback.track.isPlaying != playing && playback.allows(playing)
    }

    /// Serialize player requests. Overlapping polls share one refresh. A poll that
    /// started before a tap must not overwrite the result of the command.
    func read() async throws -> SpotifyTrack? {
        while true {
            try Task.checkCancellation()
            if let control {
                _ = await control.result
                continue
            }
            let stamp = controlID
            let song = try await poll()
            if stamp == controlID { return song }
        }
    }

    private func poll() async throws -> SpotifyTrack? {
        if let inFlight { return try await inFlight.value }
        let original = generation
        let task = Task {
            defer { if original == generation { inFlight = nil } }
            return try await self.nowPlaying(commit: false)
        }
        inFlight = task
        return try await task.value
    }

    private func nowPlaying(commit: Bool = true) async throws -> SpotifyTrack? {
        let request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/currently-playing")!)
        let (data, status, timing) = try await playerRequest(request)
        try Task.checkCancellation()
        switch status {
        case 200: sample = try SpotifyWire.playback(data, timing: timing)
        case 204: sample = nil
        case 403: throw SpotifyIssue.forbidden
        default: throw SpotifyIssue.unavailable
        }
        if commit { commitSample() }
        return sample?.track
    }

    func setPlaying(_ playing: Bool) async throws {
        try Task.checkCancellation()
        guard control == nil, browser == nil else { throw SpotifyIssue.busy }
        guard connected else { throw SpotifyIssue.expired }
        guard let expected = playback?.track.id else { throw SpotifyIssue.device }
        let stamp = UUID()
        controlID = stamp
        let operation = Task {
            defer { if controlID == stamp { control = nil } }
            // Let a pending token rotation finish before issuing the PUT.
            if let inFlight, let updated = try await inFlight.value, updated.id != expected {
                throw SpotifyIssue.changed
            }
            try Task.checkCancellation()
            try await changePlayback(playing, expected: expected)
        }
        control = operation
        try await operation.value
    }

    private func changePlayback(_ playing: Bool, expected: String) async throws {
        guard let credentials else { throw SpotifyIssue.expired }
        guard !waitForReturn, retryAt <= .now else { throw SpotifyIssue.limit(retryAt, waitForReturn) }
        guard let latest = playback else { throw SpotifyIssue.device }
        guard latest.track.id == expected else { throw SpotifyIssue.changed }
        // A read-only grant from an older release cannot gain a scope by
        // refreshing. Ask for consent only when the user taps the control.
        if !credentials.controlsPlayback {
            guard latest.track.isPlaying != playing else { return }
            guard latest.allows(playing) else { throw SpotifyIssue.restricted }
            try await authorize(clientID: credentials.clientID)
            _ = try await nowPlaying()
        } else if latest.sample.timeIntervalSinceNow < -10 {
            _ = try await nowPlaying()
        }
        try Task.checkCancellation()
        guard let playback else { throw SpotifyIssue.device }
        guard playback.track.id == expected else { throw SpotifyIssue.changed }
        guard playback.track.isPlaying != playing else { return }
        guard playback.allows(playing) else { throw SpotifyIssue.restricted }

        // No device ID, context, URI, or position. Spotify keeps the active
        // device, current queue and existing playback position.
        let endpoint = playing ? "play" : "pause"
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/" + endpoint)!)
        request.httpMethod = "PUT"
        let (data, status, _) = try await playerRequest(request)
        try Task.checkCancellation()
        switch status {
        case 204:
            // The restrictions on the previous snapshot describe the old
            // state (for example, “cannot resume” while already playing).
            // Let Spotify evaluate a queued reverse tap in the new state.
            var updated = playback.track
            updated.isPlaying = playing
            self.playback = SpotifyWire.Playback(track: updated, disallows: nil)
        case 403:
            let issue = SpotifyWire.controlError(data)
            if case .permission = issue, var updated = self.credentials {
                updated.scope = SpotifyWire.readScope
                self.credentials = updated
                try SpotifyKeychain.save(updated)
            }
            throw issue
        case 404: throw SpotifyIssue.device
        default: throw SpotifyIssue.unavailable
        }
    }

    private func playerRequest(_ request: URLRequest) async throws -> (Data, Int, PositionTiming) {
        guard var current = credentials else { throw SpotifyIssue.expired }
        guard !waitForReturn, retryAt <= .now else { throw SpotifyIssue.limit(retryAt, waitForReturn) }
        var refresh = current.expiry.timeIntervalSinceNow < 60
        for attempt in 0...1 {
            try Task.checkCancellation()
            if refresh {
                do {
                    current = try await exchange(id: current.clientID, parameters: [
                        "grant_type": "refresh_token", "refresh_token": current.refreshToken
                    ])
                } catch SpotifyIssue.expired {
                    try Task.checkCancellation()
                    disconnect()
                    throw SpotifyIssue.expired
                }
                try Task.checkCancellation()
                try SpotifyKeychain.save(current)
                credentials = current
            }

            if request.httpMethod == "PUT", !current.controlsPlayback { throw SpotifyIssue.permission }
            var authenticated = request
            authenticated.setValue("Bearer \(current.accessToken)", forHTTPHeaderField: "Authorization")
            // Time only this attempt, excluding token refreshes and any earlier 401.
            let requested = ProcessInfo.processInfo.systemUptime
            let (data, status) = try await send(authenticated)
            let timing = PositionTiming(requested: requested, received: ProcessInfo.processInfo.systemUptime)
            try Task.checkCancellation()
            switch status {
            case 401 where attempt == 0 && !refresh:
                refresh = true
            case 401:
                disconnect()
                throw SpotifyIssue.expired
            default:
                if (200..<300).contains(status) { rateLimitCount = 0 }
                return (data, status, timing)
            }
        }
        throw SpotifyIssue.unavailable
    }

    private func exchange(id: String, parameters: [String: String]) async throws -> SpotifyCredentials {
        var form = parameters
        form["client_id"] = id
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = SpotifyWire.form(form)
        let (data, status) = try await send(request)
        struct Reply: Decodable {
            let access_token: String
            let refresh_token: String?
            let expires_in: Int
            let scope: String?
        }
        struct Failure: Decodable { let error: String }
        if status == 400 || status == 401 {
            if (try? JSONDecoder().decode(Failure.self, from: data))?.error == "invalid_grant" {
                throw SpotifyIssue.expired
            }
            throw SpotifyIssue.client
        }
        guard status == 200,
              let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let refresh = reply.refresh_token ?? parameters["refresh_token"],
              !refresh.isEmpty, !reply.access_token.isEmpty, reply.expires_in > 0 else {
            throw SpotifyIssue.unavailable
        }
        let prior = parameters["grant_type"] == "refresh_token" ? credentials?.scope : SpotifyWire.scopes
        return SpotifyCredentials(clientID: id, accessToken: reply.access_token, refreshToken: refresh,
                                  expiry: Date.now.addingTimeInterval(Double(reply.expires_in)),
                                  scope: reply.scope ?? prior)
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        var request = request
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let response: URLResponse
        let data: Data
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw SpotifyIssue.network
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw SpotifyIssue.unavailable }
        if http.statusCode == 429 {
            struct Failure: Decodable { struct Detail: Decodable { let reason: String? }; let error: Detail }
            let quota = (try? JSONDecoder().decode(Failure.self, from: data))?.error.reason == "QUOTA_EXCEEDED"
            let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 60
            retryAt = Date.now.addingTimeInterval(max(1, delay))
            rateLimitCount += 1
            waitForReturn = quota || rateLimitCount > 3
            throw SpotifyIssue.limit(retryAt, waitForReturn)
        }
        return (data, http.statusCode)
    }
}

private enum SpotifyIssue: LocalizedError {
    case client, inProgress, cancelled, browser, callback, keychain, expired, forbidden, unavailable, network
    case busy, restricted, device, premium, permission, changed
    case limit(Date, Bool)

    var errorDescription: String? {
        switch self {
        case .client: return "Check the Client ID and callback address in your Spotify dashboard."
        case .inProgress: return "Finish the Spotify sign-in already open."
        case .cancelled: return "Spotify sign-in was cancelled."
        case .browser: return "Couldn’t open Spotify sign-in. Try again from Side A."
        case .callback: return "Couldn’t verify the Spotify sign-in. Please try again."
        case .keychain: return "Couldn’t save the Spotify connection in Keychain."
        case .expired: return "Reconnect Spotify to see your music."
        case .forbidden: return "Check your Spotify app’s user access and the owner’s Premium subscription."
        case .unavailable: return "Spotify isn’t responding. Try again shortly."
        case .network: return "Check your internet connection to reach Spotify."
        case .busy: return "Wait for Spotify to finish the previous request."
        case .restricted: return "Spotify won’t allow this action on the current track or device."
        case .device: return "Start a song in Spotify to activate a playback device."
        case .premium: return "Controlling playback from Side A requires Spotify Premium."
        case .permission: return "Tap again to allow Side A to pause and resume Spotify."
        case .changed: return "The song changed. Try again on the new track."
        case let .limit(date, manual):
            let time = date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated,
                                      time: .standard)
            return manual ? "Spotify limit reached. Reopen Side A after \(time)."
                          : "Spotify limit reached. Retrying after \(time)."
        }
    }
}

private struct SpotifyCredentials: Codable {
    let clientID: String
    let accessToken: String
    let refreshToken: String
    let expiry: Date
    // Older versions stored only a read grant and no scope field.
    var scope: String?
    var controlsPlayback: Bool {
        scope?.split(separator: " ").contains(Substring(SpotifyWire.controlScope)) == true
    }
}

private enum SpotifyKeychain {
    static var key: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "studio.sidea.vinyl.spotify",
         kSecAttrAccount as String: "session"]
    }

    static func load() -> SpotifyCredentials? {
        var query = key
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(SpotifyCredentials.self, from: data)
    }

    static func save(_ value: SpotifyCredentials) throws {
        let fields: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: try JSONEncoder().encode(value)
        ]
        var status = SecItemUpdate(key as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(key.merging(fields, uniquingKeysWith: { _, new in new }) as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SpotifyIssue.keychain }
    }

    static func remove() {
        SecItemDelete(key as CFDictionary)
    }
}

@MainActor
private final class SpotifyBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let anchor: UIWindow
    private var session: ASWebAuthenticationSession?
    private var pending: CheckedContinuation<URL, Error>?

    private init(window: UIWindow) { anchor = window }

    static func active() throws -> SpotifyBrowser {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .filter({ $0.activationState == .foregroundActive })
            .compactMap(\.keyWindow).first else { throw SpotifyIssue.browser }
        return SpotifyBrowser(window: window)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { anchor }

    func open(_ url: URL) async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pending = continuation
                let finish: ASWebAuthenticationSession.CompletionHandler = { [weak self] url, error in
                    Task { @MainActor in
                        if let url { self?.finish(.success(url)) }
                        else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                            self?.finish(.failure(SpotifyIssue.cancelled))
                        } else { self?.finish(.failure(SpotifyIssue.browser)) }
                    }
                }
                let session: ASWebAuthenticationSession
                if #available(iOS 17.4, *) {
                    session = ASWebAuthenticationSession(url: url, callback: .customScheme(SpotifyWire.scheme),
                                                         completionHandler: finish)
                } else {
                    session = ASWebAuthenticationSession(url: url, callbackURLScheme: SpotifyWire.scheme,
                                                         completionHandler: finish)
                }
                session.presentationContextProvider = self
                self.session = session
                if !session.start() { self.finish(.failure(SpotifyIssue.browser)) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    func cancel() {
        session?.cancel()
        finish(.failure(CancellationError()))
    }

    private func finish(_ result: Result<URL, Error>) {
        session = nil
        let current = pending
        pending = nil
        current?.resume(with: result)
    }
}

private enum SpotifyWire {
    static let scheme = "sidea-vinyl-login"
    static let redirectURI = scheme + "://callback"
    static let readScope = "user-read-currently-playing"
    static let controlScope = "user-modify-playback-state"
    static let scopes = readScope + " " + controlScope

    static func nonce() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw SpotifyIssue.callback
        }
        return base64url(Data(bytes))
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func authorizationURL(id: String, state: String, verifier: String) throws -> URL {
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var parts = URLComponents(string: "https://accounts.spotify.com/authorize")!
        parts.queryItems = [
            URLQueryItem(name: "client_id", value: id),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge)
        ]
        guard let url = parts.url else { throw SpotifyIssue.callback }
        return url
    }

    static func authorizationCode(in url: URL, state: String) throws -> String {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.host == "callback", parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let items = parts.queryItems, items.filter({ $0.name == "state" }).count == 1,
              items.first(where: { $0.name == "state" })?.value == state else { throw SpotifyIssue.callback }
        if items.contains(where: { $0.name == "error" }) { throw SpotifyIssue.cancelled }
        let codes = items.filter { $0.name == "code" }
        guard codes.count == 1, let code = codes[0].value, !code.isEmpty else { throw SpotifyIssue.callback }
        return code
    }

    static func form(_ parameters: [String: String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return Data(parameters.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&").utf8)
    }

    struct Playback {
        var track: SpotifyTrack
        let sample = Date.now
        let disallows: Restrictions?

        struct Restrictions: Decodable {
            let pausing: Bool?
            let resuming: Bool?
        }

        func allows(_ playing: Bool) -> Bool {
            (playing ? disallows?.resuming : disallows?.pausing) != true
        }
    }

    static func controlError(_ data: Data) -> SpotifyIssue {
        struct Response: Decodable {
            struct Detail: Decodable {
                let reason: String?
                let message: String?
            }
            let error: Detail
        }
        let detail = (try? JSONDecoder().decode(Response.self, from: data))?.error
        let message = detail?.message?.lowercased() ?? ""
        if detail?.reason == "PREMIUM_REQUIRED" || message.contains("premium") { return .premium }
        if detail?.reason == "NO_ACTIVE_DEVICE" || message.contains("no active device") { return .device }
        if message.contains("scope") { return .permission }
        return .restricted
    }

    static func playback(_ data: Data, timing: PositionTiming? = nil) throws -> Playback? {
        struct Payload: Decodable {
            struct Actions: Decodable { let disallows: Playback.Restrictions? }
            let actions: Actions?
            struct Song: Decodable {
                struct Artist: Decodable { let name: String }
                struct Album: Decodable {
                    struct Art: Decodable { let url: String }
                    let name: String?
                    let images: [Art]?
                }
                let type, uri, name: String?
                let artists: [Artist]?
                let album: Album?
                let duration_ms: Double?
            }
            let currently_playing_type: String?
            let is_playing: Bool
            let progress_ms: Double?
            let item: Song?
        }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else {
            throw SpotifyIssue.unavailable
        }
        guard let item = payload.item, (item.type ?? payload.currently_playing_type) == "track",
              let uri = item.uri, let title = item.name, !title.isEmpty else { return nil }
        let duration = max(0, (item.duration_ms ?? 0) / 1000)
        let position = max(0, (payload.progress_ms ?? 0) / 1000)
        let artwork = item.album?.images?.compactMap { URL(string: $0.url) }
            .first { $0.scheme == "https" && $0.host != nil }
        let song = SpotifyTrack(id: uri, title: title,
                                artist: item.artists?.map(\.name).joined(separator: ", ") ?? "",
                                album: item.album?.name ?? "", artworkURL: artwork,
                                position: duration > 0 ? min(position, duration) : position,
                                duration: duration, isPlaying: payload.is_playing)
        // Preserve the zero placeholder when Spotify omits progress.
        let report = payload.progress_ms == nil ? song : timing?.estimate(song) ?? song
        return Playback(track: report, disallows: payload.actions?.disallows)
    }
}
#endif
