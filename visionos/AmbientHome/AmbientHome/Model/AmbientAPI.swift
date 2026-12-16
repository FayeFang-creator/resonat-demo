import Foundation

/// Thin client for the FastAPI backend (resonat-demo/backend). All recommendation logic,
/// memory and explanations live server-side; the headset only renders and plays.
struct AmbientAPI {
    var base: URL

    enum APIError: LocalizedError {
        case http(Int, String)
        var errorDescription: String? {
            switch self {
            case let .http(code, body): "Server returned \(code): \(body.prefix(160))"
            }
        }
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    func scene() async throws -> HomeScene {
        try await send("ambient/scene", body: nil)
    }

    /// `style` = the object's chosen colour/style: same genre, a different lean inside it.
    /// `recent` = songs heard lately (cyanite ids); the server puts unheard ones first, and its
    /// ranking has a random nudge, so each visit can open on a different song.
    func trigger(roomID: String, objectID: String, timeOfDay: String?, style: String? = nil,
                 recent: [String] = []) async throws -> TriggerResponse {
        var body: [String: Any] = ["room_id": roomID, "object_id": objectID, "recent": recent]
        if let timeOfDay { body["time_of_day"] = timeOfDay }
        if let style { body["style"] = style }
        return try await send("ambient/trigger", body: body)
    }

    /// `mode: "anti_addiction"` makes a like record-only (the playing track stays put);
    /// a dislike in normal mode removes the track and backfills a new one.
    func feedback(sessionID: String, trackID: String, verdict: String, mode: String) async throws -> [AmbientCard] {
        let r: CardsResponse = try await send("ambient/feedback", body: [
            "session_id": sessionID, "track_id": trackID, "verdict": verdict, "mode": mode,
        ])
        return r.cards
    }

    func explain(sessionID: String, cyaniteID: String) async throws -> String {
        let r: ExplainResponse = try await send("explain", body: [
            "session_id": sessionID, "track_id": cyaniteID,
        ])
        return r.whyText
    }

    /// The now-playing bar, expanded: why this plays here and now, and a friendly word about the song.
    func narrate(sessionID: String, cyaniteID: String) async throws -> Narration {
        try await send("ambient/narrate", body: ["session_id": sessionID, "track_id": cyaniteID])
    }

    /// Persists this round's likes into the user's taste memory (evidence.md / memory.md).
    func finishRound(sessionID: String) async throws {
        let _: EmptyResponse = try await send("round/finish", body: ["session_id": sessionID])
    }

    private struct EmptyResponse: Decodable {}

    private func send<T: Decodable>(_ path: String, body: [String: Any]?) async throws -> T {
        var req = URLRequest(url: base.appending(path: path))
        req.timeoutInterval = 30
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw APIError.http(code, String(decoding: data, as: UTF8.self))
        }
        return try Self.decoder.decode(T.self, from: data)
    }
}
