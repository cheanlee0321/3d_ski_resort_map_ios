import Foundation
import CoreBluetooth
import Combine

/// Manages CoreBluetooth scanning/advertising for the offline BLE Safety Rope (cross-compatible with Android 0x5352 packets).
@MainActor
final class BleSafetyRopeManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate, CBPeripheralDelegate {
    static let serviceUUID = CBUUID(string: "53523344-0000-1000-8000-00805F9B34FB")
    static let packetCharacteristicUUID = CBUUID(string: "53523344-0001-1000-8000-00805F9B34FB")

    @Published private(set) var isActive = false
    @Published private(set) var ropeCode: String = ""
    @Published private(set) var peers: [SafetyRopePeer] = []
    @Published var sosAlert = false
    @Published var waitForMe = false
    @Published private(set) var bluetoothStateText: String = "idle"

    private var centralManager: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var characteristic: CBMutableCharacteristic?
    private var stateMachine: SafetyRopeStateMachine?
    private var broadcastTimer: Timer?
    private var seqCounter = 0
    private var memberSlot = 1
    private var latestLocation: BridgeLocationPayload?
    private var trackedPeripherals: [UUID: CBPeripheral] = [:]
    private var peripheralRssi: [UUID: Int] = [:]
    private var lastGattPollAt: [UUID: Date] = [:]

    func updateLocation(_ loc: BridgeLocationPayload?) {
        latestLocation = loc
    }

    func start(ropeCode: String, isCaptain: Bool = false) {
        let cleaned = ropeCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleaned.isEmpty else { return }
        self.ropeCode = cleaned
        self.memberSlot = isCaptain ? 0 : Int.random(in: 1...15)
        self.stateMachine = SafetyRopeStateMachine(
            expectedTeamHash: SafetyRopePacket.computeTeamHash(ropeCode: cleaned),
            mySlot: self.memberSlot
        )
        self.peers = []
        self.isActive = true

        #if !targetEnvironment(simulator)
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: .main)
        } else if centralManager?.state == .poweredOn {
            beginScanning()
        }
        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: .main)
        } else if peripheralManager?.state == .poweredOn {
            beginAdvertising()
        }
        #else
        bluetoothStateText = "simulator"
        #endif

        broadcastTimer?.invalidate()
        broadcastTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshBroadcastAndPrune()
            }
        }
    }

    func stop() {
        isActive = false
        sosAlert = false
        waitForMe = false
        broadcastTimer?.invalidate()
        broadcastTimer = nil
        centralManager?.stopScan()
        for p in trackedPeripherals.values {
            centralManager?.cancelPeripheralConnection(p)
        }
        trackedPeripherals.removeAll()
        peripheralRssi.removeAll()
        lastGattPollAt.removeAll()
        peripheralManager?.stopAdvertising()
        peripheralManager?.removeAllServices()
        characteristic = nil
        peers = []
        stateMachine = nil
        bluetoothStateText = "stopped"
    }

    private func buildCurrentPacket() -> SafetyRopePacket {
        seqCounter = (seqCounter + 1) & 0xFF
        let hash = SafetyRopePacket.computeTeamHash(ropeCode: ropeCode)
        return SafetyRopePacket(
            teamHash: hash,
            memberSlot: memberSlot,
            seq: seqCounter,
            ttl: SafetyRopePacket.maxTtl,
            isCaptain: memberSlot == 0,
            sosAlert: sosAlert,
            waitForMe: waitForMe,
            hasGps: latestLocation != nil,
            lat: latestLocation?.lat ?? 0,
            lon: latestLocation?.lon ?? 0,
            eleM: Int(latestLocation?.ele ?? 0),
            ageSec: 0,
            batteryPct: nil
        )
    }

    private func refreshBroadcastAndPrune() {
        guard isActive else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        stateMachine?.pruneStale(nowMs: nowMs)
        peers = stateMachine?.sortedPeers() ?? []

        if let char = characteristic, let pm = peripheralManager, pm.state == .poweredOn {
            let data = buildCurrentPacket().encode()
            pm.updateValue(data, for: char, onSubscribedCentrals: nil)
        }
    }

    private func beginScanning() {
        centralManager?.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        bluetoothStateText = "scanning"
    }

    private func beginAdvertising() {
        guard let pm = peripheralManager else { return }
        pm.stopAdvertising()
        let char = CBMutableCharacteristic(
            type: Self.packetCharacteristicUUID,
            properties: [.read, .notify],
            value: nil,
            permissions: [.readable]
        )
        let service = CBMutableService(type: Self.serviceUUID, primary: true)
        service.characteristics = [char]
        self.characteristic = char
        pm.removeAllServices()
        pm.add(service)
    }

    // MARK: - CBCentralManagerDelegate

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            switch state {
            case .poweredOn:
                self.bluetoothStateText = "poweredOn"
                if self.isActive { self.beginScanning() }
            case .unauthorized:
                self.bluetoothStateText = "unauthorized"
            case .poweredOff:
                self.bluetoothStateText = "poweredOff"
            default:
                self.bluetoothStateText = "unavailable"
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let rssiVal = RSSI.intValue
        if let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           mfgData.count >= SafetyRopePacket.packetSize + 2 {
            let mfgId = UInt16(mfgData[0]) | (UInt16(mfgData[1]) << 8)
            if mfgId == SafetyRopePacket.manufacturerId {
                let payload = mfgData.subdata(in: 2..<(2 + SafetyRopePacket.packetSize))
                if let packet = SafetyRopePacket.decode(payload) {
                    Task { @MainActor in
                        self.ingestDecoded(packet: packet, rssi: rssiVal)
                    }
                    return
                }
            }
        }

        // iOS-to-iOS discovery via GATT service UUID
        if let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
           serviceUUIDs.contains(Self.serviceUUID) {
            Task { @MainActor in
                guard self.isActive, let cm = self.centralManager else { return }
                let id = peripheral.identifier
                let now = Date()
                if let last = self.lastGattPollAt[id], now.timeIntervalSince(last) < 4.0 {
                    return
                }
                self.lastGattPollAt[id] = now
                self.peripheralRssi[id] = rssiVal
                self.trackedPeripherals[id] = peripheral
                peripheral.delegate = self
                cm.connect(peripheral, options: nil)
            }
        }
    }

    private func ingestDecoded(packet: SafetyRopePacket, rssi: Int) {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if stateMachine?.ingest(packet: packet, rssi: rssi, nowMs: nowMs, myLocation: latestLocation) == true {
            peers = stateMachine?.sortedPeers() ?? []
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.serviceUUID])
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.trackedPeripherals.removeValue(forKey: peripheral.identifier)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.trackedPeripherals.removeValue(forKey: peripheral.identifier)
        }
    }

    // MARK: - CBPeripheralDelegate

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            Task { @MainActor in self.centralManager?.cancelPeripheralConnection(peripheral) }
            return
        }
        peripheral.discoverCharacteristics([Self.packetCharacteristicUUID], for: service)
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil,
              let ch = service.characteristics?.first(where: { $0.uuid == Self.packetCharacteristicUUID }) else {
            Task { @MainActor in self.centralManager?.cancelPeripheralConnection(peripheral) }
            return
        }
        peripheral.readValue(for: ch)
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let data = characteristic.value
        let id = peripheral.identifier
        Task { @MainActor in
            if error == nil, let data, let packet = SafetyRopePacket.decode(data) {
                self.ingestDecoded(packet: packet, rssi: self.peripheralRssi[id] ?? -75)
            }
            self.centralManager?.cancelPeripheralConnection(peripheral)
        }
    }

    // MARK: - CBPeripheralManagerDelegate

    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        let state = peripheral.state
        Task { @MainActor in
            if state == .poweredOn && self.isActive {
                self.beginAdvertising()
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        Task { @MainActor in
            guard error == nil, self.isActive, peripheral.state == .poweredOn else { return }
            peripheral.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID],
                CBAdvertisementDataLocalNameKey: "SR3D-\(self.ropeCode.prefix(4))",
            ])
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        Task { @MainActor in
            if let char = self.characteristic, request.characteristic.uuid == char.uuid {
                let data = self.buildCurrentPacket().encode()
                guard request.offset >= 0, request.offset <= data.count else {
                    peripheral.respond(to: request, withResult: .invalidOffset)
                    return
                }
                request.value = data.subdata(in: request.offset..<data.count)
                peripheral.respond(to: request, withResult: .success)
            } else {
                peripheral.respond(to: request, withResult: .attributeNotFound)
            }
        }
    }
}
