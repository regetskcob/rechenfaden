// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import Foundation
import Testing
@testable import RechenfadenKit

@MainActor
struct TipJarTests {
    struct Failure: LocalizedError { var errorDescription: String? { "kaputt" } }

    func history() -> TipHistory {
        let name = "tips-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return TipHistory(defaults: d)
    }

    func jar(_ offers: [TipOffer], history: TipHistory? = nil) -> TipJar {
        TipJar(history: history ?? self.history()) { offers }
    }

    let all = [TipOffer(tip: .large, displayPrice: "9,99 €"),
               TipOffer(tip: .small, displayPrice: "1,99 €"),
               TipOffer(tip: .medium, displayPrice: "4,99 €")]

    @Test func productIDs() {
        #expect(Tip.productIDs == ["de.kalkarit.rechenfaden.tip.small",
                                   "de.kalkarit.rechenfaden.tip.medium",
                                   "de.kalkarit.rechenfaden.tip.large"])
        #expect(Tip(productID: "de.kalkarit.rechenfaden.tip.medium") == .medium)
        #expect(Tip(productID: "de.kalkarit.rechenfaden.pro") == nil)
    }

    @Test func loadSortsSmallToLarge() async {
        let j = jar(all)
        await j.load()
        #expect(j.phase == .ready)
        #expect(j.offers.map(\.tip) == [.small, .medium, .large])
    }

    @Test func noOffersMeansUnavailable() async {
        let j = jar([])
        await j.load()
        #expect(j.phase == .unavailable)
        let failing = TipJar(history: history()) { throw Failure() }
        await failing.load()
        #expect(failing.phase == .unavailable)
    }

    @Test func completedPurchaseThanksAndIsRemembered() async {
        let h = history()
        let j = jar(all, history: h)
        await j.load()
        await j.buy(.medium) { .completed }
        #expect(j.phase == .thanked(.medium))
        #expect(j.hasTipped)
        #expect(h.count == 1)
        // A new jar (the next start) still knows.
        #expect(jar(all, history: h).hasTipped)
        j.reset()
        #expect(j.phase == .ready)
    }

    @Test func cancelledUnverifiedAndPendingDoNotCount() async {
        let j = jar(all)
        await j.load()
        await j.buy(.small) { .cancelled }
        #expect(j.phase == .ready)
        await j.buy(.small) { .unverified }
        guard case .failed = j.phase else { Issue.record("expected .failed"); return }
        await j.buy(.small) { .pending }
        #expect(j.phase == .pending)
        #expect(!j.hasTipped)
    }

    @Test func approvedLaterThanksOnlyWhilePending() async {
        let j = jar(all)
        await j.load()
        await j.buy(.large) { .pending }
        j.completedLater(.large)
        #expect(j.phase == .thanked(.large))
        #expect(j.tipCount == 1)
        j.reset()
        j.completedLater(.small)   // for example at the next start: counts without a word
        #expect(j.phase == .ready)
        #expect(j.tipCount == 2)
    }

    @Test func errorsAndUnknownTipsAreHandled() async {
        let j = jar([TipOffer(tip: .small, displayPrice: "1,99 €")])
        await j.load()
        var called = false
        await j.buy(.large) { called = true; return .completed }
        #expect(!called)
        await j.buy(.small) { throw Failure() }
        #expect(j.phase == .failed("kaputt"))
        #expect(!j.hasTipped)
    }
}
