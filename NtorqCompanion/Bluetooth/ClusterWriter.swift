import CoreBluetooth
import NtorqProtocol

/// The only code in the app allowed to send anything to the cluster.
///
/// It can only send an `Outbound` message, as write-without-response (fast; the dashboard
/// streams ~30 messages/s back, so waiting for a reply per message added visible delay).
/// `ScooterLink` respects iOS flow control through `canSend` and `peripheralIsReady`.
/// CI checks that this is the single file that sends, that it sends from one place, and
/// that the bytes always come from `Outbound`.
struct ClusterWriter {
    let peripheral: CBPeripheral
    let characteristic: CBCharacteristic

    var canSend: Bool {
        !characteristic.properties.contains(.writeWithoutResponse) || peripheral.canSendWriteWithoutResponse
    }

    func send(_ message: Outbound) -> [UInt8] {
        let frame = message.bytes
        let type: CBCharacteristicWriteType =
            characteristic.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        peripheral.writeValue(Data(frame), for: characteristic, type: type)
        return frame
    }
}
