// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Daniel Bocksteger (@regetskcob), https://github.com/regetskcob

import CoreBluetooth
import Observation
import RechenfadenKit

/// The Bluetooth connection to a laser measuring device.
///
/// The characteristics a device offers decide which `LaserDialect` it speaks, not its name: STABILA devices are said
/// to use Leica's protocol under their own name. A device without a known dialect leaves its full list in the log.
/// Quirks of the Leica X series, after github.com/dsisnero/disto: the reply channel must be subscribed before any
/// command counts, and a trigger sent within the first moments after the start commands is dropped.
@Observable
final class LaserMeter: NSObject {
    enum State: Equatable {
        case off, searching, connecting, ready
        /// The connection cannot work until the user changes something.
        case blocked(String)
    }

    struct Device: Identifiable, Equatable {
        let id: UUID
        let name: String
    }

    struct Entry: Identifiable {
        let id: Int
        let time = Date.now
        let text: String
    }

    private(set) var state = State.off
    private(set) var devices: [Device] = []
    private(set) var name = ""
    private(set) var battery: Int?
    private(set) var last: LaserReading?
    private(set) var isMeasuring = false
    /// What went wrong last, if the connection may still recover.
    private(set) var problem: String?
    private(set) var log: [Entry] = []

    @ObservationIgnored var onReading: (LaserReading) -> Void = { _ in }

    private enum ID {
        static func leica(_ short: String) -> CBUUID { CBUUID(string: "3AB1\(short)-F831-4395-B29D-570977D5BF94") }
        static let leicaService = leica("0100"), model = leica("010C")
        static let distance = leica("0101"), oldCommand = leica("0109")
        static let measurement = leica("010D"), command = leica("0120"), reply = leica("0121"), event = leica("0122")
        /// Bosch uses one characteristic for both directions, under either of these.
        static let bosch = [CBUUID(string: "02A6C0D1-0451-4000-B000-FB3210111989"), CBUUID(string: "00004301-0000-0041-5253-534F46540000")]
        static let boschService = CBUUID(string: "FDE8"), boschPipe = CBUUID(string: "00005301-0000-0041-5253-534F46540000")
        static let level = CBUUID(string: "2A19"), keyboard = CBUUID(string: "1812")
        static let makers = [leicaService, boschService, boschPipe]
    }

    /// What a device of a supported maker calls itself.
    private static func isMeter(_ name: String) -> Bool {
        let name = name.lowercased()
        return ["disto", "leica", "stabila", "bosch", "glm", "plr"].contains { name.contains($0) } || name.wholeMatch(of: /ld[ -]?\d{3}.*/) != nil
    }

    private static let remembered = "laser"
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var found: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var decoder: LaserDecoder?
    @ObservationIgnored private var command: CBCharacteristic?
    @ObservationIgnored private var openServices = 0
    @ObservationIgnored private var pendingSubscriptions: Set<CBUUID> = []
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var entries = 0
    @ObservationIgnored private var isPractice = false
    /// Whether to look for devices as soon as Bluetooth is ready.
    @ObservationIgnored private var isWanted = false

    /// Bluetooth starts only here, because it makes the system ask for permission.
    func search() {
        problem = nil
        devices = []
        isWanted = true
        if let central { begin(central) } else {
            state = .searching
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    /// Worth a place next to the keypad: connected, or asleep after it was in use.
    var isInUse: Bool { state == .ready || (state == .connecting && last != nil) }

    /// Picks up the device of the last time, without asking anyone who never used one.
    func resume() {
        if state == .off, UserDefaults.standard.string(forKey: Self.remembered) != nil { search() }
    }

    func stopSearch() {
        isWanted = UserDefaults.standard.string(forKey: Self.remembered) != nil
        guard state == .searching else { return }
        central?.stopScan()
        state = .off
    }

    func connect(_ id: UUID) {
        guard let central, let device = found[id] else { return }
        central.stopScan()
        peripheral = device
        device.delegate = self
        name = device.name ?? "Messgerät"
        state = .connecting
        note("Verbinde mit \(name)")
        central.connect(device)
    }

    /// Lets go of the device and does not reconnect on the next launch.
    func disconnect() {
        UserDefaults.standard.removeObject(forKey: Self.remembered)
        isWanted = false
        let old = peripheral
        reset()
        state = .off
        note("Getrennt")
        if let old { central?.cancelPeripheralConnection(old) }
    }

    func measure() {
        guard state == .ready, !isMeasuring else { return }
        isMeasuring = true
        problem = nil
        if isPractice { practise(); return }
        guard let decoder else { return }
        for (step, packet) in decoder.dialect.trigger.enumerated() {
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300 * step))
                self?.send(packet)
            }
        }
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self else { return }
            isMeasuring = false
            problem = "Kein Messwert angekommen. Drücke noch einmal oder miss am Gerät."
            note("Keine Antwort auf die Messung, Startbefehle werden wiederholt")
            decoder.dialect.start.forEach(send)
        }
    }

    var logText: String {
        log.map { "\($0.time.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3)))) \($0.text)" }.joined(separator: "\n")
    }

    // MARK: Connection

    private func begin(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: break
        case .unknown, .resetting: state = .searching; return
        case .poweredOff: state = .blocked("Bluetooth ist ausgeschaltet."); return
        case .unauthorized: state = .blocked("Rechenfaden darf Bluetooth nicht benutzen. Erlaube es in den Einstellungen unter Datenschutz."); return
        default: state = .blocked("Dieses Gerät kann kein Bluetooth."); return
        }
        state = .searching
        if let id = UserDefaults.standard.string(forKey: Self.remembered).flatMap(UUID.init),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            found[id] = known
            connect(id)
            return
        }
        // A device the system holds as a keyboard is connected already and does not advertise.
        for device in central.retrieveConnectedPeripherals(withServices: ID.makers + [ID.keyboard]) { offer(device, name: device.name, isKnown: false) }
        // An advertisement need not contain the service, so the name counts as well.
        central.scanForPeripherals(withServices: nil)
        note("Suche läuft")
    }

    private func offer(_ device: CBPeripheral, name: String?, isKnown: Bool) {
        guard isKnown || name.map(Self.isMeter) == true,
              !devices.contains(where: { $0.id == device.identifier }) else { return }
        found[device.identifier] = device
        devices.append(Device(id: device.identifier, name: name ?? "Messgerät"))
        note("Gefunden: \(name ?? "ohne Namen")")
    }

    private func reset() {
        starting?.cancel()
        waiting?.cancel()
        command = nil
        decoder = nil
        openServices = 0
        pendingSubscriptions = []
        isMeasuring = false
        isPractice = false
        battery = nil
        peripheral = nil
    }

    private func subscribed(to id: CBUUID) {
        guard pendingSubscriptions.remove(id) != nil, pendingSubscriptions.isEmpty, let dialect = decoder?.dialect else { return }
        starting = Task { [weak self] in
            dialect.start.forEach { self?.send($0) }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, let peripheral else { return }
            state = .ready
            problem = nil
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.remembered)
            isWanted = true
            note("Bereit")
        }
    }

    private func send(_ packet: Data) {
        guard let peripheral, let command else { return }
        note("→ \(Self.describe(packet))")
        peripheral.writeValue(packet, for: command, type: command.properties.contains(.write) ? .withResponse : .withoutResponse)
    }

    private static func describe(_ packet: Data) -> String {
        let text = String(decoding: packet, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        if !text.isEmpty, text.allSatisfy({ $0.isASCII && !$0.isNewline && $0 >= " " }) { return text }
        return packet.map { String(format: "%02x", $0) }.joined()
    }

    private func receive(_ packet: Data) {
        note("← \(packet.map { String(format: "%02x", $0) }.joined())")
        for event in decoder?.feed(packet) ?? [] {
            switch event {
            case .reading(let reading): take(reading)
            case .other(let text): note(text)
            case .failed:
                note("Kein brauchbarer Messwert")
                if isMeasuring { finishMeasuring(); problem = "Das Gerät konnte nicht messen. Ziele auf eine andere Fläche." }
            }
        }
    }

    private func take(_ reading: LaserReading) {
        // Right after subscribing the device may repeat a measurement from before.
        guard state == .ready else { note("\(reading.text) von vor der Verbindung, nicht übernommen"); return }
        guard reading.counter == nil || reading != last else { note("\(reading.text) doppelt gesendet, nicht übernommen"); return }
        finishMeasuring()
        problem = nil
        last = reading
        note("Messwert \(reading.text)" + (reading.inclination.map { ", Neigung \(NumberText.string($0, maxDecimals: 1))°" } ?? ""))
        onReading(reading)
    }

    private func finishMeasuring() {
        waiting?.cancel()
        isMeasuring = false
    }

    private func note(_ text: String) {
        entries += 1
        log.append(Entry(id: entries, text: text))
        if log.count > 300 { log.removeFirst(log.count - 300) }
    }

    // MARK: Practice device

    /// The simulator has no Bluetooth. This stand-in sends packets the way real devices do.
    func startPractice(_ dialect: LaserDialect) {
        reset()
        isPractice = true
        decoder = LaserDecoder(dialect)
        name = dialect == .leicaX ? "Übungsgerät Leica" : "Übungsgerät Bosch"
        battery = 80
        state = .ready
    }

    private func practise() {
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self, let dialect = decoder?.dialect else { return }
            let count = UInt16((last?.counter ?? 0) + 1) & 0x3fff
            receive(dialect.practicePacket(metres: Float.random(in: 1.5...8), counter: count))
        }
    }

    private func explain(_ error: any Error) -> String {
        let code = (error as NSError).code
        if error is CBATTError, [CBATTError.insufficientAuthentication, .insufficientEncryption, .insufficientAuthorization].map(\.rawValue).contains(code) {
            return "Das Gerät ist noch nicht gekoppelt. Bestätige die Kopplung und verbinde neu."
        }
        if error is CBError, [CBError.peerRemovedPairingInformation, .encryptionTimedOut].map(\.rawValue).contains(code) {
            return "Die Kopplung passt nicht mehr. Entferne das Gerät in den Bluetooth-Einstellungen und verbinde neu."
        }
        return error.localizedDescription
    }
}

// The manager runs on the main queue, so all callbacks arrive on the main actor.
extension LaserMeter: @MainActor CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        note("Bluetooth: Zustand \(central.state.rawValue)")
        if central.state != .poweredOn { reset() }
        if isWanted || central.state != .poweredOn { begin(central) } else { state = .off }
    }

    func centralManager(_ central: CBCentralManager, didDiscover device: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        offer(device, name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? device.name, isKnown: services.contains(where: ID.makers.contains))
    }

    func centralManager(_ central: CBCentralManager, didConnect device: CBPeripheral) {
        guard device == peripheral else { return }
        note("Verbunden, lese Dienste")
        device.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: (any Error)?) {
        guard device == peripheral else { return }
        let text = error.map(explain) ?? "Die Verbindung kam nicht zustande."
        note("Verbinden fehlgeschlagen: \(text)")
        reset()
        state = .off
        problem = text
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: (any Error)?) {
        guard device == peripheral else { return }
        note("Verbindung beendet\(error.map { ": \($0.localizedDescription)" } ?? "")")
        let wasReady = state == .ready
        reset()
        if let error { problem = explain(error) }
        // The device switches itself off to save power. A waiting connection picks it up when it wakes.
        if wasReady { problem = nil; connect(device.identifier) } else { state = .off }
    }
}

extension LaserMeter: @MainActor CBPeripheralDelegate {
    func peripheral(_ device: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard device == peripheral else { return }
        let services = device.services ?? []
        guard !services.isEmpty else { refuse(error.map(explain) ?? "Das Gerät bietet keine Dienste an."); return }
        openServices = services.count
        for service in services { device.discoverCharacteristics(nil, for: service) }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard device == peripheral else { return }
        let all = service.characteristics ?? []
        note("Dienst \(service.uuid.uuidString): \(all.map { "\($0.uuid.uuidString)/\($0.properties.rawValue)" }.joined(separator: " "))")
        openServices -= 1
        for item in all where [ID.level, ID.model].contains(item.uuid) { device.readValue(for: item) }
        if decoder == nil { recognise(all, of: device) }
        if openServices == 0, decoder == nil {
            refuse("Dieses Gerät spricht kein bekanntes Protokoll. Was es anbietet, steht im Protokoll unten. Versuche den Tastaturmodus.")
        }
    }

    private func recognise(_ all: [CBCharacteristic], of device: CBPeripheral) {
        func find(_ id: CBUUID) -> CBCharacteristic? { all.first { $0.uuid == id } }
        let dialect: LaserDialect, listening: [CBCharacteristic]
        if let measurement = find(ID.measurement), let reply = find(ID.reply), let command = find(ID.command) {
            (dialect, listening, self.command) = (.leicaX, [measurement, reply, find(ID.event)].compactMap(\.self), command)
        } else if let distance = find(ID.distance), let command = find(ID.oldCommand) {
            (dialect, listening, self.command) = (.leicaD, [distance], command)
        } else if let pipe = all.first(where: { ID.bosch.contains($0.uuid) }) {
            (dialect, listening, command) = (name.uppercased().contains("PLR") ? .boschPLR : .boschGLM, [pipe], pipe)
        } else { return }
        note("Protokoll \(dialect.rawValue)")
        decoder = LaserDecoder(dialect)
        pendingSubscriptions = Set(listening.map(\.uuid))
        for item in listening { device.setNotifyValue(true, for: item) }
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor item: CBCharacteristic, error: (any Error)?) {
        guard device == peripheral else { return }
        if let error {
            note("Abonnieren \(item.uuid.uuidString.prefix(8)) fehlgeschlagen: \(error.localizedDescription)")
            // Events are only extra information in the log.
            if item.uuid != ID.event { refuse(explain(error)); return }
        }
        subscribed(to: item.uuid)
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor item: CBCharacteristic, error: (any Error)?) {
        guard device == peripheral else { return }
        if let error { note("Lesen \(item.uuid.uuidString.prefix(8)): \(error.localizedDescription)"); return }
        let data = item.value ?? Data()
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        switch item.uuid {
        case ID.measurement, ID.distance: receive(data)
        case _ where ID.bosch.contains(item.uuid): receive(data)
        case ID.level: battery = data.first.map(Int.init); note("Batterie \(battery ?? 0) %")
        case ID.model: note("Modell \(text)")
        case ID.reply: note("← \(text)")
        case ID.event: note("Ereignis \(text)")
        default: break
        }
    }

    func peripheral(_ device: CBPeripheral, didWriteValueFor item: CBCharacteristic, error: (any Error)?) {
        guard device == peripheral, let error else { return }
        note("Schreiben fehlgeschlagen: \(error.localizedDescription)")
        finishMeasuring()
        problem = explain(error)
    }

    private func refuse(_ text: String) {
        note(text)
        let old = peripheral
        reset()
        state = .off
        problem = text
        if let old { central?.cancelPeripheralConnection(old) }
    }
}
