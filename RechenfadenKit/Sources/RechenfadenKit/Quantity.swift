// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

public enum NumberText {
    /// Input and output are German throughout, independent of the device region.
    public static let locale = Locale(identifier: "de_DE")

    /// Amounts and prices get two decimals, but a price such as 0,3123 €/kWh keeps all of its own.
    static func isMoney(_ value: Double, unit: String) -> Bool {
        guard unit.hasPrefix("€"), unit != "€", abs(value) < 100 else { return unit.hasPrefix("€") }
        return abs((value * 100).rounded() - value * 100) < 1e-6
    }

    public static func string(_ value: Double, maxDecimals: Int = 6, money: Bool = false) -> String {
        let value = value == 0 ? 0 : value
        let magnitude = abs(value)
        let text: String
        if magnitude >= 1e15 || (magnitude < 1e-6 && magnitude > 0) {
            text = value.formatted(.number.notation(.scientific).precision(.significantDigits(1...6)).locale(locale))
        } else if money {
            let whole = abs(value - value.rounded()) < 0.005
            text = value.formatted(.number.precision(.fractionLength(whole ? 0...0 : 2...2)).locale(locale))
        } else if magnitude < 0.01 && magnitude > 0 {
            text = value.formatted(.number.precision(.significantDigits(1...3)).locale(locale))
        } else {
            text = value.formatted(.number.precision(.fractionLength(0...maxDecimals)).locale(locale))
        }
        return text.replacingOccurrences(of: "-", with: "−")
    }
}

/// A number with its dimensions, such as 52 with [€: 1, m: −2].
public struct Quantity: Hashable, Sendable {
    public var value: Double
    public var dimensions: [String: Double]
    public var isPercent: Bool
    /// The unit it was typed in or is shown in. Rounding needs it: 14,6 cm become 15 cm, not 0 m.
    var unit: String?

    public init(_ value: Double, _ dimensions: [String: Double] = [:], isPercent: Bool = false, unit: String? = nil) {
        self.unit = unit
        self.value = value
        self.dimensions = dimensions.filter { abs($0.value) > 1e-9 }
        self.isPercent = isPercent
    }

    /// 10 % counts as 0,1 everywhere except in sums.
    var plain: Quantity { isPercent ? Quantity(value / 100) : self }

    func combined(with other: Quantity, sign: Double) throws(CalculationError) -> Quantity {
        let left = plain, right = other.plain
        if sign < 0 && right.value == 0 { throw .divisionByZero }
        let dimensions = left.dimensions.merging(right.dimensions.mapValues { $0 * sign }) { $0 + $1 }
        // Two rows of 14,6 cm are still centimetres, an area is not.
        let unit = right.dimensions.isEmpty ? left.unit : left.dimensions.isEmpty && sign > 0 ? right.unit : nil
        return Quantity(sign > 0 ? left.value * right.value : left.value / right.value, dimensions, unit: unit).withoutMixedVolumes
    }

    /// Litres are kept apart from cubic metres, so 40 l stay 40 l. Where both meet, they cancel out:
    /// 2 m³ ÷ 40 l is 50, and 5 l × 145 €/m³ is money. A plain dose such as 5 l/m³ stays as it is.
    private var withoutMixedVolumes: Quantity {
        guard let litres = dimensions["l"], let metres = dimensions["m"] else { return self }
        var count = 0.0
        if litres <= -1, metres >= 3 { count = min(-litres, metres / 3).rounded(.down) }
        else if litres >= 1, metres <= -3, dimensions.count > 2 { count = -min(litres, -metres / 3).rounded(.down) }
        var result = dimensions
        result["l"] = litres + count; result["m"] = metres - 3 * count
        return Quantity(value * pow(1000, count), result)
    }

    /// Litres written as cubic metres.
    private var inMetres: Quantity {
        guard let litres = dimensions["l"] else { return self }
        var result = dimensions
        result["l"] = nil; result["m", default: 0] += 3 * litres
        return Quantity(value * pow(0.001, litres), result)
    }

    /// The same amount measured in the dimensions of `other`, for sums and comparisons. A bare number fits everything.
    func aligned(to other: Quantity) throws(CalculationError) -> Quantity {
        if dimensions.isEmpty || other.dimensions.isEmpty || Parser.sameDimensions(self, other) { return self }
        let one = Quantity(1, other.dimensions).inMetres, mine = inMetres
        guard Parser.sameDimensions(mine, one) else { throw .mismatch(other.unitText, unitText) }
        return Quantity(mine.value / one.value, other.dimensions)
    }

    /// `nil` when the unit measures something else.
    public func value(in unit: String) -> Double? {
        let one = Units.quantity(unit)
        guard !isPercent, !dimensions.isEmpty, let same = try? aligned(to: one) else { return nil }
        return same.value / one.value
    }

    /// How much one step of rounding is, in base units.
    var roundingStep: Double {
        guard let unit else { return 1 }
        let one = Units.quantity(unit)
        return Parser.sameDimensions(self, one) ? one.value : 1
    }

    /// The units this can be shown in. Empty when there is no choice.
    public var unitChoices: [String] { Units.families.first { value(in: $0[0]) != nil } ?? [] }

    public var unitText: String {
        func part(_ entries: [(key: String, value: Double)], separator: String) -> String {
            entries.map { key, exponent in
                let e = abs(exponent)
                let suffix = e == 1 ? "" : e == 2 ? "²" : e == 3 ? "³" : "^" + NumberText.string(e)
                return key + suffix
            }.joined(separator: separator)
        }
        let sorted = dimensions.sorted { $0.key < $1.key }
        let upper = part(sorted.filter { $0.value > 0 }, separator: "·")
        let lower = part(sorted.filter { $0.value < 0 }, separator: "/")
        if lower.isEmpty { return upper }
        return (upper.isEmpty ? "1" : upper) + "/" + lower
    }

    public var text: String {
        if isPercent { return NumberText.string(value) + " %" }
        let unit = unitText
        let number = NumberText.string(value, maxDecimals: unit.isEmpty ? 6 : 3, money: NumberText.isMoney(value, unit: unit))
        return unit.isEmpty ? number : number + " " + unit
    }
}

public enum Units {
    /// Factor to the base unit.
    static let base: [String: (Double, String)] = [
        "m": (1, "m"), "cm": (0.01, "m"), "mm": (0.001, "m"), "€": (1, "€"), "h": (1, "h"), "min": (1.0 / 60, "h"),
        "km": (1000, "m"), "l": (1, "l"), "kg": (1, "kg"), "g": (0.001, "kg"), "t": (1000, "kg"), "kWh": (1, "kWh"), "Stk": (1, "Stk"),
    ]

    static let families = [["mm", "cm", "m", "km"], ["cm²", "m²"], ["l", "m³"], ["min", "h"], ["g", "kg", "t"], ["m/h", "km/h"]]

    static func quantity(_ text: String) -> Quantity {
        var factor = 1.0, dimensions: [String: Double] = [:]
        for (index, side) in text.split(separator: "/").enumerated() {
            for part in side.split(separator: "·") where part != "1" {
                var name = String(part), exponent = 1.0
                if let caret = name.firstIndex(of: "^") {
                    exponent = Double(name[name.index(after: caret)...].replacingOccurrences(of: ",", with: ".")) ?? 1
                    name = String(name[..<caret])
                } else if name.hasSuffix("²") { exponent = 2; name.removeLast() } else if name.hasSuffix("³") { exponent = 3; name.removeLast() }
                let (unitFactor, unit) = base[name] ?? (1, name)
                let signed = index == 0 ? exponent : -exponent
                factor *= pow(unitFactor, signed)
                dimensions[unit, default: 0] += signed
            }
        }
        return Quantity(factor, dimensions, unit: text)
    }
}
