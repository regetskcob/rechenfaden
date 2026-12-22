// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation

/// All sheets in one JSON file. Written atomically; an unreadable file is kept aside, never overwritten.
public struct SheetStore: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }

    private struct Contents: Codable {
        var version: Int? = 1
        var sheets: [Sheet]
    }

    /// The file is there but cannot be opened right now. It must not be overwritten.
    public enum Failure: Error { case unreadable }

    public func load() throws -> [Sheet]? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { throw Failure.unreadable }
        do {
            return try JSONDecoder().decode(Contents.self, from: data).sheets
        } catch {
            let aside = url.deletingPathExtension().appendingPathExtension("defekt-\(Int(Date.now.timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: url, to: aside)
            throw error
        }
    }

    public func save(_ sheets: [Sheet]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Contents(sheets: sheets)).write(to: url, options: .atomic)
    }
}
