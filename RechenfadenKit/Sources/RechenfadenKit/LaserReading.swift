// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// One result of a measuring device, always in metres, square metres or cubic metres.
public struct LaserReading: Hashable, Sendable {
    /// Rounded to three decimals, for a length the millimetre such devices are accurate to.
    public let value: Double
    /// "m", "m²" or "m³".
    public let unit: String
    /// Degrees, if the device reports it.
    public let inclination: Double?
    /// Tells a repeated packet from a second measurement with the same result, if the device counts.
    public let counter: Int?

    /// `nil` for values no device can have measured.
    public init?(_ value: Double, unit: String = "m", inclination: Double? = nil, counter: Int? = nil) {
        // The longest range among the supported devices is 200 m.
        guard value.isFinite, value >= 0.001, value <= (unit == "m" ? 300 : 1e6) else { return nil }
        self.value = (value * 1000).rounded() / 1000
        self.unit = unit
        self.inclination = inclination.flatMap { $0.isFinite ? $0 : nil }
        self.counter = counter
    }

    /// Reads what a device in keyboard mode types, such as "5.746 m". A number without a unit counts as metres
    /// if it has decimals. Feet and inches are refused instead of being taken for metres.
    public init?(typed text: String) {
        guard let match = text.wholeMatch(of: /\s*(\d+)([.,]\d+)?\s*(mm|cm|m[²³23]?)?\s*/), match.output.2 != nil || match.output.3 != nil,
              let number = Double(match.output.1 + (match.output.2 ?? "").replacing(",", with: ".")) else { return nil }
        switch match.output.3 {
        case "mm": self.init(number / 1000)
        case "cm": self.init(number / 100)
        case "m²", "m2": self.init(number, unit: "m²")
        case "m³", "m3": self.init(number, unit: "m³")
        default: self.init(number)
        }
    }

    public var text: String { "\(NumberText.string(value, maxDecimals: 3)) \(unit)" }
}
