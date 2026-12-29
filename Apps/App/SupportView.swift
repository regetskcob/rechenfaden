// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import RechenfadenKit
import StoreKit
import SwiftUI

/// Connects the tip jar to StoreKit. Keeps the loaded products, buying needs them.
enum TipStore {
    private static var products: [Tip: Product] = [:]
    private static var listener: Task<Void, Never>?

    static let jar = TipJar(history: TipHistory(), loader: load)

    @concurrent private static func load() async throws -> [TipOffer] {
        let loaded = try await Product.products(for: Tip.productIDs)
        return await keep(loaded)
    }

    private static func keep(_ loaded: [Product]) -> [TipOffer] {
        loaded.compactMap { product in
            guard let tip = Tip(productID: product.id) else { return nil }
            products[tip] = product
            return TipOffer(tip: tip, displayPrice: product.displayPrice)
        }
    }

    static func product(_ tip: Tip) -> Product? { products[tip] }

    /// Consumables must be finished, or StoreKit delivers them again and again.
    static func outcome(_ result: Product.PurchaseResult) async -> TipOutcome {
        switch result {
        case .success(.verified(let transaction)):
            await transaction.finish()
            return .completed
        case .success(.unverified(let transaction, _)):
            await transaction.finish()
            return .unverified
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: return .cancelled
        }
    }

    /// Once at the start: finishes and counts purchases that were confirmed outside the dialog.
    static func startListening() {
        guard listener == nil else { return }
        listener = Task {
            for await update in StoreKit.Transaction.updates {
                switch update {
                case .verified(let transaction):
                    guard let tip = Tip(productID: transaction.productID) else { continue }
                    await transaction.finish()
                    if transaction.revocationDate == nil { jar.completedLater(tip) }
                case .unverified(let transaction, _):
                    if Tip(productID: transaction.productID) != nil { await transaction.finish() }
                }
            }
        }
    }
}

private extension Tip {
    var title: String {
        switch self {
        case .small: "Kleines Trinkgeld"
        case .medium: "Mittleres Trinkgeld"
        case .large: "Großes Trinkgeld"
        }
    }

    var symbol: String {
        switch self {
        case .small: "cup.and.saucer"
        case .medium: "takeoutbag.and.cup.and.straw"
        case .large: "fork.knife"
        }
    }
}

/// What Rechenfaden is and, in the App Store version, a voluntary tip. Without offers (a build from source) only the
/// link to GitHub remains.
struct SupportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    private let jar = TipStore.jar

    private static let repository = URL(string: "https://github.com/regetskcob/rechenfaden")!
    private static let privacy = URL(string: "https://kalkar-it.de/rechenfaden/datenschutz/")!
    private static let imprint = URL(string: "https://kalkar-it.de/rechenfaden/impressum/")!

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label {
                            Text("Rechenfaden ist frei und quelloffen")
                        } icon: {
                            Image(systemName: jar.hasTipped ? "heart.fill" : "heart").foregroundStyle(.pink)
                        }
                        .font(.headline)
                        Text("Alle Funktionen gibt es für alle, ohne Abo und ohne Werbung. Wer die Entwicklung unterstützen möchte, kann ein Trinkgeld geben. Es schaltet nichts frei.")
                            .foregroundStyle(.secondary)
                        if jar.hasTipped { Text("Danke, dass du Rechenfaden unterstützt hast.").foregroundStyle(.secondary) }
                    }
                    .padding(.vertical, 4)
                }
                tips
                Section {
                    Link(destination: Self.repository) { Label("Quelltext auf GitHub", systemImage: "chevron.left.forwardslash.chevron.right") }
                    Link(destination: Self.privacy) { Label("Datenschutz", systemImage: "hand.raised") }
                    Link(destination: Self.imprint) { Label("Impressum", systemImage: "info.circle") }
                } footer: {
                    Text("Trinkgelder laufen über Apple. Rechenfaden selbst erhebt dabei keine Daten.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Rechenfaden unterstützen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
            .task { await jar.load() }
        }
        #if targetEnvironment(macCatalyst)
        .frame(minWidth: 480, minHeight: 520)
        #endif
    }

    @ViewBuilder private var tips: some View {
        switch jar.phase {
        case .idle, .loading:
            Section("Trinkgeld") { ProgressView().frame(maxWidth: .infinity) }
        case .unavailable:
            EmptyView()
        case .thanked:
            Section("Trinkgeld") {
                VStack(spacing: 8) {
                    Image(systemName: "heart.fill").font(.largeTitle).foregroundStyle(.pink).accessibilityHidden(true)
                    Text("Vielen Dank!").font(.title3.bold())
                    Text("Dein Trinkgeld hilft, Rechenfaden weiterzuentwickeln.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Fertig") { jar.reset() }.padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        default:
            Section {
                ForEach(jar.offers) { offer in
                    HStack {
                        Label(offer.tip.title, systemImage: offer.tip.symbol)
                        Spacer()
                        if jar.phase == .purchasing(offer.tip) {
                            ProgressView().controlSize(.small)
                        } else {
                            Button(offer.displayPrice) { buy(offer.tip) }
                                .buttonStyle(.bordered)
                                .disabled(jar.isBusy)
                                .accessibilityLabel("\(offer.tip.title), \(offer.displayPrice)")
                        }
                    }
                }
            } header: {
                Text("Trinkgeld")
            } footer: {
                switch jar.phase {
                case .pending: Text("Der Kauf wartet auf Bestätigung. Sobald er bestätigt ist, zählt das Trinkgeld.")
                case .failed(let message): Text(message).foregroundStyle(.red)
                default: Text("Einmalig, kein Abo. Der Preis richtet sich nach deinem App Store.")
                }
            }
        }
    }

    private func buy(_ tip: Tip) {
        guard let product = TipStore.product(tip) else { return }
        Task { await jar.buy(tip) { await TipStore.outcome(try await purchase(product)) } }
    }
}
