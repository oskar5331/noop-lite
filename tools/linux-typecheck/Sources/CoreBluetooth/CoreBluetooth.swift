// Minimal CoreBluetooth surface for Linux type-checking only. Bodies are inert.
import Foundation

public let CBAdvertisementDataLocalNameKey = "kCBAdvDataLocalName"
public let CBAdvertisementDataServiceUUIDsKey = "kCBAdvDataServiceUUIDs"
public let CBAdvertisementDataTxPowerLevelKey = "kCBAdvDataTxPowerLevel"
public let CBAdvertisementDataServiceDataKey = "kCBAdvDataServiceData"
public let CBAdvertisementDataManufacturerDataKey = "kCBAdvDataManufacturerData"
public let CBAdvertisementDataIsConnectable = "kCBAdvDataIsConnectable"
public let CBCentralManagerScanOptionAllowDuplicatesKey = "kCBScanOptionAllowDuplicates"
public let CBCentralManagerOptionRestoreIdentifierKey = "kCBRestoreIdentifierKey"
public let CBCentralManagerOptionShowPowerAlertKey = "kCBInitOptionShowPowerAlert"
public let CBCentralManagerRestoredStatePeripheralsKey = "kCBRestoredPeripherals"
public let CBCentralManagerRestoredStateScanServicesKey = "kCBRestoredScanServices"
public let CBConnectPeripheralOptionNotifyOnDisconnectionKey = "kCBConnectOptionNotifyOnDisconnection"

public final class CBUUID: NSObject, @unchecked Sendable {
    public let uuidString: String
    public init(string: String) { uuidString = string.uppercased() }
    public init(nsuuid: UUID) { uuidString = nsuuid.uuidString }
    public init(data: Data) { uuidString = data.map { String(format: "%02X", $0) }.joined() }
    public var data: Data { Data() }
    public override var description: String { uuidString }
    public override func isEqual(_ object: Any?) -> Bool { (object as? CBUUID)?.uuidString == uuidString }
    public override var hash: Int { uuidString.hashValue }
}

public enum CBManagerState: Int, Sendable { case unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn }
public enum CBManagerAuthorization: Int, Sendable { case notDetermined, restricted, denied, allowedAlways }
public enum CBPeripheralState: Int, Sendable { case disconnected, connecting, connected, disconnecting }
public enum CBCharacteristicWriteType: Int, Sendable { case withResponse, withoutResponse }
public struct CBCharacteristicProperties: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let broadcast = Self(rawValue: 1), read = Self(rawValue: 2),
        writeWithoutResponse = Self(rawValue: 4), write = Self(rawValue: 8),
        notify = Self(rawValue: 16), indicate = Self(rawValue: 32)
}

public let CBErrorDomain = "CBErrorDomain"
public let CBATTErrorDomain = "CBATTErrorDomain"
public struct CBError: Error, Sendable {
    public enum Code: Int, Sendable {
        case unknown = 0, invalidParameters, invalidHandle, notConnected, outOfSpace, operationCancelled,
             connectionTimeout, peripheralDisconnected, uuidNotAllowed, alreadyAdvertising,
             connectionFailed, connectionLimitReached, unknownDevice, operationNotSupported,
             peerRemovedPairingInformation, encryptionTimedOut, tooManyLEPairedDevices
    }
    public let code: Code
    public init(_ code: Code) { self.code = code }
    public static var errorDomain: String { CBErrorDomain }
    public static let unknown = Code.unknown, connectionTimeout = Code.connectionTimeout,
        peripheralDisconnected = Code.peripheralDisconnected, connectionFailed = Code.connectionFailed,
        peerRemovedPairingInformation = Code.peerRemovedPairingInformation,
        encryptionTimedOut = Code.encryptionTimedOut, operationCancelled = Code.operationCancelled,
        notConnected = Code.notConnected
}
public struct CBATTError: Error, Sendable {
    public enum Code: Int, Sendable {
        case success = 0, invalidHandle, readNotPermitted, writeNotPermitted, invalidPdu,
             insufficientAuthentication, requestNotSupported, invalidOffset, insufficientAuthorization,
             prepareQueueFull, attributeNotFound, attributeNotLong, insufficientEncryptionKeySize,
             invalidAttributeValueLength, unlikelyError, insufficientEncryption, unsupportedGroupType,
             insufficientResources
    }
    public let code: Code
    public init(_ code: Code) { self.code = code }
    public static var errorDomain: String { CBATTErrorDomain }
    public static let insufficientAuthentication = Code.insufficientAuthentication,
        insufficientEncryption = Code.insufficientEncryption,
        insufficientAuthorization = Code.insufficientAuthorization,
        requestNotSupported = Code.requestNotSupported, readNotPermitted = Code.readNotPermitted,
        writeNotPermitted = Code.writeNotPermitted
}

open class CBAttribute: NSObject { open var uuid: CBUUID { CBUUID(string: "0000") } }
open class CBService: CBAttribute {
    open var characteristics: [CBCharacteristic]? { nil }
    open weak var peripheral: CBPeripheral?
    open var isPrimary: Bool { true }
}
open class CBCharacteristic: CBAttribute {
    open var value: Data? { nil }
    open var isNotifying: Bool { false }
    open var properties: CBCharacteristicProperties { [] }
    open weak var service: CBService?
    open var descriptors: [CBDescriptor]? { nil }
}
open class CBDescriptor: CBAttribute { open var value: Any? { nil } }

open class CBPeer: NSObject { open var identifier: UUID { UUID() } }
open class CBPeripheral: CBPeer {
    open weak var delegate: CBPeripheralDelegate?
    open var name: String? { nil }
    open var state: CBPeripheralState { .disconnected }
    open var services: [CBService]? { nil }
    open var canSendWriteWithoutResponse: Bool { true }
    open func discoverServices(_ uuids: [CBUUID]?) {}
    open func discoverCharacteristics(_ uuids: [CBUUID]?, for service: CBService) {}
    open func discoverDescriptors(for characteristic: CBCharacteristic) {}
    open func readValue(for characteristic: CBCharacteristic) {}
    open func writeValue(_ data: Data, for characteristic: CBCharacteristic, type: CBCharacteristicWriteType) {}
    open func setNotifyValue(_ enabled: Bool, for characteristic: CBCharacteristic) {}
    open func readRSSI() {}
    open func maximumWriteValueLength(for type: CBCharacteristicWriteType) -> Int { 20 }
}

open class CBManager: NSObject {
    open var state: CBManagerState { .unknown }
    open class var authorization: CBManagerAuthorization { .allowedAlways }
    open var authorization: CBManagerAuthorization { .allowedAlways }
}
open class CBCentralManager: CBManager {
    open weak var delegate: CBCentralManagerDelegate?
    open var isScanning: Bool { false }
    public override init() { super.init() }
    public init(delegate: CBCentralManagerDelegate?, queue: DispatchQueue?, options: [String: Any]? = nil) {
        super.init(); self.delegate = delegate
    }
    open func scanForPeripherals(withServices: [CBUUID]?, options: [String: Any]? = nil) {}
    open func stopScan() {}
    open func connect(_ peripheral: CBPeripheral, options: [String: Any]? = nil) {}
    open func cancelPeripheralConnection(_ peripheral: CBPeripheral) {}
    open func retrievePeripherals(withIdentifiers: [UUID]) -> [CBPeripheral] { [] }
    open func retrieveConnectedPeripherals(withServices: [CBUUID]) -> [CBPeripheral] { [] }
}

public protocol CBCentralManagerDelegate: NSObjectProtocol {
    func centralManagerDidUpdateState(_ central: CBCentralManager)
}
public extension CBCentralManagerDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {}
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {}
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {}
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {}
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {}
}
public protocol CBPeripheralDelegate: NSObjectProtocol {}
