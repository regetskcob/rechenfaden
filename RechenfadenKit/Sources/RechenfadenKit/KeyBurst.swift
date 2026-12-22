// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// Tells a measuring device in keyboard mode from a person typing: the device sends its value faster than anyone types.
public struct KeyBurst: Sendable {
    public enum Outcome: Hashable, Sendable {
        case measured(LaserReading)
        /// Ordinary typing, to be handled key by key. A line break stands for the return key.
        case typed(String)
    }

    /// The longest pause between two characters of one value, in seconds.
    public static let pause = 0.15
    private var text = ""
    private var last = 0.0

    public init() {}

    public var isEmpty: Bool { text.isEmpty }

    /// Values start with a digit. Everything else goes its usual way.
    public func accepts(_ character: Character) -> Bool {
        if character.isASCII, character.isNumber { return true }
        return !text.isEmpty && ",. mc²³\n".contains(character)
    }

    /// Returns what came before, if `character` belongs to something new.
    public mutating func add(_ character: Character, at time: TimeInterval) -> Outcome? {
        let earlier = !text.isEmpty && time - last > Self.pause ? finish() : nil
        text.append(character)
        last = time
        return earlier
    }

    public mutating func finish() -> Outcome {
        defer { text = "" }
        // Up to three characters are within reach of quick fingers.
        if text.filter({ $0 != "\n" }).count >= 4, let reading = LaserReading(typed: text) { return .measured(reading) }
        return .typed(text)
    }
}
