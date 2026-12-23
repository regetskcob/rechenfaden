// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation
import Observation

// Tip jar, the same as in Blende: the app stays free and open source with every feature for everyone. In the
// App Store version a voluntary tip supports the development. It unlocks nothing and never asks by itself.
//
// This file knows nothing about StoreKit. Loading the offers and buying come in as functions (Apps/App/SupportView.swift),
// so the flow can be tested without a store.

/// The three tips. The product IDs are consumables in App Store Connect, the prices come from the store.
public enum Tip: String, CaseIterable, Identifiable, Sendable {
    case small, medium, large

    public var id: String { rawValue }
    public var productID: String { "de.kalkarit.rechenfaden.tip.\(rawValue)" }

    public init?(productID: String) {
        guard let tip = Tip.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = tip
    }

    public static var productIDs: [String] { allCases.map(\.productID) }
}

/// A tip with its price as the store shows it.
public struct TipOffer: Equatable, Sendable, Identifiable {
    public let tip: Tip
    public let displayPrice: String
    public var id: String { tip.id }

    public init(tip: Tip, displayPrice: String) {
        self.tip = tip
        self.displayPrice = displayPrice
    }
}

/// How a purchase ended, independent of StoreKit.
public enum TipOutcome: Equatable, Sendable {
    /// Paid and confirmed by StoreKit.
    case completed
    /// Paid, but the signature could not be checked. Does not count as a tip.
    case unverified
    /// Waits for approval, for example by a parent.
    case pending
    case cancelled
}

/// Remembers on this device only how many tips were given. Consumables cannot be restored, and nothing more than a
/// small heart depends on it.
public struct TipHistory {
    private let defaults: UserDefaults
    private static let countKey = "tips.count"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var count: Int { defaults.integer(forKey: Self.countKey) }

    public func record() { defaults.set(count + 1, forKey: Self.countKey) }
}

@MainActor @Observable
public final class TipJar {
    public enum Phase: Equatable, Sendable {
        case idle, loading
        /// No offers, for example in a build from source without a store.
        case unavailable
        case ready
        case purchasing(Tip)
        case pending
        case thanked(Tip)
        case failed(String)
    }

    public private(set) var phase: Phase = .idle
    public private(set) var offers: [TipOffer] = []
    /// Tips given on this device.
    public private(set) var tipCount: Int
    public var hasTipped: Bool { tipCount > 0 }

    private let history: TipHistory
    private let loader: @Sendable () async throws -> [TipOffer]

    public init(history: TipHistory, loader: @escaping @Sendable () async throws -> [TipOffer]) {
        self.history = history
        self.loader = loader
        tipCount = history.count
    }

    public var isBusy: Bool {
        if case .purchasing = phase { return true }
        return phase == .loading
    }

    /// Loads the offers, sorted from small to large. Does nothing while they are already there.
    public func load() async {
        guard !isBusy, offers.isEmpty else { return }
        phase = .loading
        let loaded = (try? await loader()) ?? []
        offers = Tip.allCases.compactMap { tip in loaded.first { $0.tip == tip } }
        phase = offers.isEmpty ? .unavailable : .ready
    }

    /// `purchase` runs the actual purchase and finishes the transaction.
    public func buy(_ tip: Tip, purchase: () async throws -> TipOutcome) async {
        guard !isBusy, offers.contains(where: { $0.tip == tip }) else { return }
        phase = .purchasing(tip)
        do {
            switch try await purchase() {
            case .completed:
                count()
                phase = .thanked(tip)
            case .unverified: phase = .failed("Der Kauf ließ sich nicht bestätigen.")
            case .pending: phase = .pending
            case .cancelled: phase = .ready
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// A purchase that was confirmed later. Says thanks only if the view is waiting for it.
    public func completedLater(_ tip: Tip) {
        count()
        if phase == .pending { phase = .thanked(tip) }
    }

    /// Back to the choice after the thanks or an error.
    public func reset() {
        guard !isBusy else { return }
        phase = offers.isEmpty ? .unavailable : .ready
    }

    private func count() {
        history.record()
        tipCount = history.count
    }
}
