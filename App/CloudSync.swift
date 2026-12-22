// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import CloudKit
import SwiftUI
import RechenfadenKit

/// Keeps the sheets the same on all devices, one private iCloud record per sheet.
/// What wins when devices disagree is decided in `SyncBook`; this class only carries it out.
@Observable
final class CloudSync {
    enum Status: Equatable { case off, noAccount, working, upToDate, waiting(String) }
    private(set) var status = Status.off

    /// What has to survive a restart.
    private struct Memory: Codable {
        var engine: CKSyncEngine.State.Serialization?
        var book = SyncBook()
        /// The server's bookkeeping for each record, needed to notice conflicts.
        var records: [UUID: Data] = [:]
        var hasFetched = false
        /// Written by a newer version of the app. Left alone until this one can read them.
        var unreadable: Set<UUID> = []
        /// The build that wrote this, to look at the unreadable ones again after an update.
        var build: String?
        /// The user cleared the iCloud data. These stay on this device and go up again only once they are edited.
        var cleared: Set<UUID> = []
    }

    private static let container = "iCloud.de.kalkar-it.rechenfaden", zone = CKRecordZone.ID(zoneName: "Blaetter")
    /// Raise it when older versions could no longer read a record without losing something.
    private static let format = 2

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var memory = Memory()
    /// Exactly what is on its way, since the sheet may change meanwhile.
    @ObservationIgnored private var underway: [UUID: Sheet] = [:]
    @ObservationIgnored private let file: URL

    init(file: URL) { self.file = file }

    /// A build without the iCloud entitlement would crash when it asks for the container.
    private static var isEntitled: Bool { Bundle.main.object(forInfoDictionaryKey: "SyncsWithICloud") as? String == "YES" }

    /// `fresh` when the stored sheets could not be read, so that everything is fetched again.
    func start(for model: AppModel, fresh: Bool) {
        self.model = model
        guard Self.isEntitled, engine == nil else { return }
        if fresh { try? FileManager.default.removeItem(at: file) }
        if let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode(Memory.self, from: data) { memory = stored } else { model.backUp() }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        if !memory.unreadable.isEmpty, memory.build != build {
            // The bookmark is past those records, so only starting over brings them again.
            memory.engine = nil
            memory.hasFetched = false
            memory.unreadable = []
        }
        memory.build = build
        status = .working
        engine = CKSyncEngine(CKSyncEngine.Configuration(database: CKContainer(identifier: Self.container).privateCloudDatabase, stateSerialization: memory.engine, delegate: self))
        refresh()
    }

    /// Pushes may be late or missing, so look when the app comes to the front.
    func refresh() {
        guard let engine else { return }
        Task {
            guard (try? await CKContainer(identifier: Self.container).accountStatus()) == .available else { status = .noAccount; return }
            if status == .noAccount { status = .working }
            do { try await engine.fetchChanges() } catch { status = .waiting("Wartet auf iCloud.") }
        }
    }

    // MARK: Changes made here

    func changed(_ id: UUID) {
        memory.cleared.remove(id)
        guard let engine, memory.hasFetched, !memory.unreadable.contains(id), let sheet = model?.sheets.first(where: { $0.id == id }) else { return }
        guard memory.records[id] != nil || !memory.book.unsent([sheet]).isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(name(id))])
    }

    func deleted(_ id: UUID) {
        guard let engine else { return }
        engine.state.remove(pendingRecordZoneChanges: [.saveRecord(name(id))])
        if memory.records[id] != nil { engine.state.add(pendingRecordZoneChanges: [.deleteRecord(name(id))]) }
    }

    private func name(_ id: UUID) -> CKRecord.ID { CKRecord.ID(recordName: id.uuidString, zoneID: Self.zone) }

    /// Sheets the cloud has never seen, once it is known what is already there.
    private func sendUnsent() {
        guard let engine, let model, memory.hasFetched else { return }
        let ids = memory.book.unsent(model.sheets).filter { !memory.unreadable.contains($0) && !memory.cleared.contains($0) }
        guard !ids.isEmpty else { return }
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
        engine.state.add(pendingRecordZoneChanges: ids.map { .saveRecord(name($0)) })
    }

    // MARK: Records

    fileprivate func record(for recordID: CKRecord.ID) -> CKRecord? {
        guard let id = UUID(uuidString: recordID.recordName), !memory.unreadable.contains(id), let sheet = model?.sheets.first(where: { $0.id == id }),
              let content = try? JSONEncoder().encode(sheet) else {
            engine?.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return nil
        }
        let record = memory.records[id].flatMap(Self.unpack) ?? CKRecord(recordType: "Blatt", recordID: recordID)
        record.encryptedValues["inhalt"] = content
        record["format"] = Self.format
        underway[id] = sheet
        return record
    }

    private static func pack(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        return coder.encodedData
    }

    private static func unpack(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        return CKRecord(coder: coder)
    }

    private func take(_ record: CKRecord) {
        guard let engine, let model, let id = UUID(uuidString: record.recordID.recordName) else { return }
        guard (record["format"] as? Int ?? 0) <= Self.format, let data: Data = record.encryptedValues["inhalt"],
              let sheet = try? JSONDecoder().decode(Sheet.self, from: data), sheet.id == id, !sheet.lines.isEmpty else {
            memory.unreadable.insert(id)
            engine.state.remove(pendingRecordZoneChanges: [.saveRecord(record.recordID)])
            return
        }
        memory.unreadable.remove(id)
        memory.cleared.remove(id)
        memory.records[id] = Self.pack(record)
        let deleting = Set(engine.state.pendingRecordZoneChanges.compactMap { change -> UUID? in
            if case .deleteRecord(let record) = change { UUID(uuidString: record.recordName) } else { nil }
        })
        carryOut(memory.book.receive(sheet, sheets: model.sheets, deleting: deleting))
    }

    private func carryOut(_ steps: [SyncBook.Step]) {
        guard let engine, let model else { return }
        for step in steps {
            switch step {
            case .put(let sheet, let old):
                model.takeOver(sheet, replacing: old)
                // The change waiting here has been settled with it.
                engine.state.remove(pendingRecordZoneChanges: [.saveRecord(name(sheet.id))])
            case .remove(let id): model.dropSheet(id)
            case .send(let id): engine.state.add(pendingRecordZoneChanges: [.saveRecord(name(id))])
            case .keepAfterAll(let id): engine.state.remove(pendingRecordZoneChanges: [.deleteRecord(name(id))])
            }
        }
    }

    private func remember() {
        // Sheets first: the bookmark must never be ahead of what is stored.
        guard model?.saveNow() == true, let data = try? JSONEncoder().encode(memory) else { return }
        try? data.write(to: file, options: .atomic)
    }

    private func startOver() {
        memory.book.forgetAll()
        memory.records = [:]
        memory.hasFetched = false
        memory.unreadable = []
        memory.cleared = []
    }

    // MARK: Events

    fileprivate func handle(_ event: CKSyncEngine.Event) {
        guard engine != nil, let model else { return }
        switch event {
        case .stateUpdate(let update):
            memory.engine = update.stateSerialization
            remember()
        case .accountChange(let change):
            switch change.changeType {
            case .signIn: status = .working
            case .signOut: startOver(); status = .noAccount
            case .switchAccounts: startOver(); status = .working
            @unknown default: break
            }
            remember()
        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where deletion.zoneID == Self.zone {
                // Someone cleared the iCloud data. The sheets on this device stay.
                if deletion.reason != .encryptedDataReset { memory.cleared.formUnion(memory.book.agreed.keys) }
                memory.book.forgetAll()
                memory.records = [:]
                if deletion.reason == .encryptedDataReset { sendUnsent() }
            }
            remember()
        case .fetchedRecordZoneChanges(let changes):
            for change in changes.modifications { take(change.record) }
            for deletion in changes.deletions {
                guard let id = UUID(uuidString: deletion.recordID.recordName) else { continue }
                memory.records[id] = nil
                memory.unreadable.remove(id)
                carryOut(memory.book.receiveDeletion(of: id, sheets: model.sheets))
            }
            remember()
        case .sentRecordZoneChanges(let changes):
            for record in changes.savedRecords {
                guard let id = UUID(uuidString: record.recordID.recordName) else { continue }
                memory.records[id] = Self.pack(record)
                guard let sent = underway.removeValue(forKey: id) else { continue }
                memory.book.sent(sent)
                // What happened to the sheet during the upload has not gone out with it.
                if let now = model.sheets.first(where: { $0.id == id }) {
                    if now.title != sent.title || now.lines != sent.lines || now.pinned != sent.pinned || now.isTemplate != sent.isTemplate || !now.linksLike(sent) { engine?.state.add(pendingRecordZoneChanges: [.saveRecord(record.recordID)]) }
                } else { engine?.state.add(pendingRecordZoneChanges: [.deleteRecord(record.recordID)]) }
            }
            for record in changes.deletedRecordIDs {
                guard let id = UUID(uuidString: record.recordName) else { continue }
                memory.records[id] = nil
                memory.book.forget(id)
            }
            changes.failedRecordSaves.forEach(recover)
            remember()
        case .didFetchChanges:
            memory.hasFetched = true
            sendUnsent()
            settle()
        case .willSendChanges: status = .working
        case .didSendChanges: settle()
        case .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges, .sentDatabaseChanges: break
        @unknown default: break
        }
    }

    private func settle() {
        guard let engine, status != .noAccount else { return }
        if case .waiting = status, !engine.state.pendingRecordZoneChanges.isEmpty { return }
        guard memory.hasFetched else { return }
        status = memory.unreadable.isEmpty ? .upToDate : .waiting("Ein Blatt braucht eine neuere Version der App.")
    }

    private func recover(_ failure: CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave) {
        guard let engine, let id = UUID(uuidString: failure.record.recordID.recordName) else { return }
        underway[id] = nil
        let again = CKSyncEngine.PendingRecordZoneChange.saveRecord(failure.record.recordID)
        switch failure.error.code {
        case .serverRecordChanged:
            if let server = failure.error.serverRecord { take(server) }
        case .zoneNotFound, .userDeletedZone:
            memory.records[id] = nil
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
            engine.state.add(pendingRecordZoneChanges: [again])
        case .unknownItem:
            memory.records[id] = nil
            engine.state.add(pendingRecordZoneChanges: [again])
        case .quotaExceeded:
            engine.state.add(pendingRecordZoneChanges: [again])
            status = .waiting("Dein iCloud-Speicher ist voll.")
        case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated, .operationCancelled:
            // The engine tries again by itself.
            status = .waiting("Wartet auf iCloud.")
        default:
            engine.state.add(pendingRecordZoneChanges: [again])
            status = .waiting(failure.error.localizedDescription)
        }
    }

    fileprivate func pendingChanges(in context: CKSyncEngine.SendChangesContext) -> [CKSyncEngine.PendingRecordZoneChange] {
        engine?.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) } ?? []
    }
}

extension CloudSync: nonisolated CKSyncEngineDelegate {
    nonisolated func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async { await handle(event) }

    nonisolated func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = await pendingChanges(in: context)
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { await self.record(for: $0) }
    }
}

/// Below the list of sheets, so it is clear where they are.
struct CloudStatus: View {
    let status: CloudSync.Status

    var body: some View {
        if let (text, symbol) = label {
            Label(text, systemImage: symbol).font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal)
        }
    }

    private var label: (String, String)? {
        switch status {
        case .off: nil
        case .noAccount: ("Nur auf diesem Gerät. Melde dich bei iCloud an, um abzugleichen.", "icloud.slash")
        case .working: ("Wird abgeglichen …", "arrow.triangle.2.circlepath.icloud")
        case .upToDate: ("Auf allen Geräten gleich", "checkmark.icloud")
        case .waiting(let reason): (reason, "exclamationmark.icloud")
        }
    }
}
