import Foundation
import SwiftUI
import UIKit

// Mirrors backend/app.py `/ambient/*` responses. Decoded with .convertFromSnakeCase.

struct HomeScene: Decodable {
    var rooms: [Room]
    let timeOfDay: [String]
    let currentTimeOfDay: String
}

struct Room: Decodable, Identifiable {
    let id: String
    let name: String
    let mood: String
    let origin: [Float]
    let accent: String
    var objects: [HomeObject]

    var originVector: SIMD3<Float> { SIMD3(origin) }
    var accentColor: Color { Color(uiColor: accentUIColor) }
    var accentUIColor: UIColor { UIColor(hex: accent) }
}

struct HomeObject: Decodable, Identifiable {
    let id: String
    let name: String
    let shape: String
    let position: [Float]
    let story: String
    let tags: [String]
    /// Material = music family, the same across the whole house (brass = jazz everywhere).
    let material: MaterialInfo?

    var positionVector: SIMD3<Float> { SIMD3(position) }
}

struct MaterialInfo: Decodable, Equatable {
    let label: String
    let family: String
}

struct TriggerResponse: Decodable {
    let sessionId: String
    let roomId: String
    let objectId: String
    let timeOfDay: String
    let interpretation: String
    let cards: [AmbientCard]
}

struct AmbientCard: Decodable, Identifiable, Equatable {
    let trackId: String
    let cyaniteId: String
    let title: String
    let artist: String
    let score: Double?
    let audioUrl: String
    let objectWhy: ObjectWhy

    var id: String { trackId }
}

/// The "object → shared tags → track" chain. `from` is which signal layer the tag came from:
/// "object", "time" or "room".
struct ObjectWhy: Decodable, Equatable {
    let text: String
    let matched: [MatchedTag]
    /// The one line under the song: "Because the moka pot is aluminium, and aluminium swings to
    /// **jazz** …". Markdown bold marks the key words.
    var because: String? = nil
}

struct MatchedTag: Decodable, Equatable, Hashable {
    let tag: String
    let from: String
}

struct CardsResponse: Decodable {
    let cards: [AmbientCard]
}

struct Narration: Decodable, Equatable {
    let why: String
    let story: String
}

struct ExplainResponse: Decodable {
    let whyText: String
}

extension SIMD3 where Scalar == Float {
    init(_ array: [Float]) {
        self.init(array.count > 0 ? array[0] : 0,
                  array.count > 1 ? array[1] : 0,
                  array.count > 2 ? array[2] : 0)
    }
}

extension UIColor {
    convenience init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255,
                  alpha: 1)
    }
}
