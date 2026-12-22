// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// The languages measuring devices speak over Bluetooth. None is published by its maker:
/// - Leica: github.com/dsisnero/disto (MIT), checked by its author on an X4. The D series is described there from other projects.
/// - Bosch GLM: github.com/emlama/glm-mcp (MIT), checked by its author on a GLM 50 C.
/// - Bosch PLR: github.com/Kriechi/ble-bosch-plr-30-c (MIT), checked by its author on a PLR 30 C.
public enum LaserDialect: String, CaseIterable, Sendable {
    case leicaX, leicaD, boschGLM, boschPLR

    /// Sent once after subscribing. The Leica X series must enter app mode (300) before reporting (100) counts.
    public var start: [Data] {
        switch self {
        case .leicaX: ["getSoftwareVersion app", "raiseEvent 300", "raiseEvent 100"].map(Self.line)
        case .leicaD: []
        case .boschGLM, .boschPLR: [Self.bosch(0x55, [1, 0])]
        }
    }

    /// Fires the laser. The GLM needs the command twice: the first one switches the laser on.
    public var trigger: [Data] {
        switch self {
        case .leicaX: [Self.line("raiseEvent 10")]
        case .leicaD: [Data("g".utf8)]
        case .boschGLM: [Self.bosch(0x56, [0]), Self.bosch(0x56, [0])]
        case .boschPLR: [Self.bosch(0x40, [0])]
        }
    }

    /// A measurement as a device would send it, for trying the app without one.
    public func practicePacket(metres: Float, counter: UInt16) -> Data {
        func little<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.littleEndian, Array.init) }
        let length = little(metres.bitPattern), count = little(counter), rest = [UInt8](repeating: 0, count: 8)
        switch self {
        case .leicaX: return Data(length + rest + [9, 0, 24, 0, 0, 0] + count)
        case .leicaD: return Data(length)
        case .boschGLM, .boschPLR:
            let frame = [0xc0, 0x55, 0x10, 0x06, 0x08] + count + length + rest
            return Data(frame + [Self.checksum(frame)])
        }
    }

    private static func line(_ text: String) -> Data { Data((text + "\r\n").utf8) }

    private static func bosch(_ command: UInt8, _ payload: [UInt8]) -> Data {
        let bytes = [0xc0, command, UInt8(payload.count)] + payload
        return Data(bytes + [checksum(bytes)])
    }

    /// CRC-8 with polynomial 0xA6 and start value 0xAA.
    static func checksum(_ bytes: some Sequence<UInt8>) -> UInt8 {
        bytes.reduce(0xaa) { crc, byte in (0..<8).reduce(crc ^ byte) { crc, _ in crc & 0x80 != 0 ? crc << 1 ^ 0xa6 : crc << 1 } }
    }
}

public enum LaserEvent: Hashable, Sendable {
    case reading(LaserReading)
    /// The device tried to measure and could not.
    case failed
    /// Part of the conversation that is no result, such as the first side of an area.
    case other(String)
}

/// Turns the packets of one device into results.
public struct LaserDecoder: Sendable {
    public let dialect: LaserDialect
    private var buffer: [UInt8] = []

    public init(_ dialect: LaserDialect) { self.dialect = dialect }

    public mutating func feed(_ packet: Data) -> [LaserEvent] {
        let bytes = [UInt8](packet)
        switch dialect {
        case .leicaX:
            // Distance, inclination and direction as floats, three unit codes, then a word with a 14-bit counter.
            // The distance is in metres whatever unit the device shows.
            guard bytes.count >= 20 else { return [.other("Paket zu kurz")] }
            let counter = (Int(bytes[18]) | Int(bytes[19]) << 8) & 0x3fff
            return [Self.length(Self.float(bytes, 0), inclination: Self.float(bytes, 4) * 180 / .pi, counter: counter)]
        case .leicaD:
            guard bytes.count >= 4 else { return [.other("Paket zu kurz")] }
            return [Self.length(Self.float(bytes, 0))]
        case .boschGLM, .boschPLR:
            return bosch(bytes)
        }
    }

    // MARK: Bosch

    /// Frames are `c0 55 10 <type> <flags> <counter u16> <three floats> <checksum>` and may arrive split or joined.
    private mutating func bosch(_ bytes: [UInt8]) -> [LaserEvent] {
        // The PLR answers its trigger with the length in steps of 0.05 mm.
        if buffer.isEmpty, bytes.count == 7, bytes.starts(with: [0, 4]), LaserDialect.checksum(bytes.dropLast()) == bytes[6] {
            return [Self.length(Double(Self.word(bytes, 2)) / 20000)]
        }
        buffer += bytes
        var events: [LaserEvent] = []
        while let start = buffer.indices.first(where: { buffer[$0...].prefix(3).elementsEqual([0xc0, 0x55, 0x10].prefix(buffer.count - $0)) }) {
            buffer.removeFirst(start)
            guard buffer.count >= 20 else { return events }
            let frame = Array(buffer[..<20])
            guard LaserDialect.checksum(frame.dropLast()) == frame[19] else {
                // A false header or a damaged frame: go on looking right behind it.
                buffer.removeFirst()
                events.append(.other("Prüfsumme falsch"))
                continue
            }
            buffer.removeFirst(20)
            events.append(Self.result(of: frame))
        }
        buffer = []
        return events
    }

    private static func result(of frame: [UInt8]) -> LaserEvent {
        let value = float(frame, 7), counter = Int(frame[5]) | Int(frame[6]) << 8
        func result(_ unit: String) -> LaserEvent { LaserReading(value, unit: unit, counter: counter).map(LaserEvent.reading) ?? .other("Ohne Wert") }
        // The two lowest bits say from which edge the device measured.
        switch frame[3] >> 2 {
        case 1, 16, 17: return result("m")
        case 4, 15, 18, 19: return result("m²")
        case 7: return result("m³")
        // It sends many values per second, which would flood the sheet.
        case 2: return .other("Dauermessung, nicht übernommen")
        case 63: return .failed
        case let kind: return .other("Zwischenschritt \(kind)")
        }
    }

    // MARK: Bytes

    private static func length(_ metres: Double, inclination: Double? = nil, counter: Int? = nil) -> LaserEvent {
        LaserReading(metres, inclination: inclination, counter: counter).map(LaserEvent.reading) ?? .failed
    }

    private static func word(_ bytes: [UInt8], _ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[at + $1]) << (8 * UInt32($1)) } }
    private static func float(_ bytes: [UInt8], _ at: Int) -> Double { Double(Float(bitPattern: word(bytes, at))) }
}
