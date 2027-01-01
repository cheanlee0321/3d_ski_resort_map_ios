import Foundation
import CoreBluetooth
import Combine

/// Manages CoreBluetooth scanning/advertising for the offline BLE Safety Rope (cross-compatible with Android 0x5352 packets).
@MainActor
final class BleSafetyRopeManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralManagerDelegate {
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
        let data = buildCurrentPacket().encode()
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
        pm.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID],
            CBAdvertisementDataLocalNameKey: "SR3D-\(ropeCode.prefix(4))",
        ])
        _ = data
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
        guard let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
              mfgData.count >= SafetyRopePacket.packetSize + 2 else {
            return
        }
        let mfgId = UInt16(mfgData[0]) | (UInt16(mfgData[1]) << 8)
        guard mfgId == SafetyRopePacket.manufacturerId else { return }
        let payload = mfgData.subdata(in: 2..<(2 + SafetyRopePacket.packetSize))
        guard let packet = SafetyRopePacket.decode(payload) else { return }
        let rssiVal = RSSI.intValue

        Task { @MainActor in
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            if self.stateMachine?.ingest(packet: packet, rssi: rssiVal, nowMs: nowMs, myLocation: self.latestLocation) == true {
                self.peers = self.stateMachine?.sortedPeers() ?? []
            }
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

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        Task { @MainActor in
            if let char = self.characteristic, request.characteristic.uuid == char.uuid {
                let data = self.buildCurrentPacket().encode()
                request.value = data
                peripheral.respond(to: request, withResult: .success)
            } else {
                peripheral.respond(to: request, withResult: .attributeNotFound)
            }
        }
    }
}
