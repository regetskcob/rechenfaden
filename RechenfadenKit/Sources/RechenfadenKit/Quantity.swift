// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

public enum NumberText {
    /// Input and output are German throughout, independent of the device region.
    public static let locale = Locale(identifier: "de_DE")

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

    public init(_ value: Double, _ dimensions: [String: Double] = [:], isPercent: Bool = false) {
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
        return Quantity(sign > 0 ? left.value * right.value : left.value / right.value, dimensions)
    }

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
        let number = NumberText.string(value, maxDecimals: unit.isEmpty ? 6 : 3, money: unit == "€" || (unit.hasPrefix("€") && abs(value) >= 100))
        return unit.isEmpty ? number : number + " " + unit
    }
}

public enum Units {
    /// Factor to the base unit.
    static let base: [String: (Double, String)] = [
        "m": (1, "m"), "cm": (0.01, "m"), "mm": (0.001, "m"), "€": (1, "€"), "h": (1, "h"), "min": (1.0 / 60, "h"),
        "km": (1000, "m"), "l": (1, "l"), "kg": (1, "kg"), "kWh": (1, "kWh"), "Stk": (1, "Stk"),
    ]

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
        return Quantity(factor, dimensions)
    }
}
