import CoreBluetooth
import NtorqProtocol

/// The only code in the app allowed to send anything to the cluster.
///
/// It can only send an `Outbound` message (keepalive, navigation control, navigation text).
/// CI checks that this is the single file that sends, that it sends from one place, and
/// that the bytes always come from `Outbound`.
struct ClusterWriter {
    let peripheral: CBPeripheral
    let characteristic: CBCharacteristic

    /// Sends one message. Returns the bytes sent, or nil when iOS's send buffer is full.
    func send(_ message: Outbound) -> [UInt8]? {
        let frame = message.bytes
        let noResponse = characteristic.properties.contains(.writeWithoutResponse)
        if noResponse, !peripheral.canSendWriteWithoutResponse { return nil }
        peripheral.writeValue(Data(frame), for: characteristic,
                              type: noResponse ? .withoutResponse : .withResponse)
        return frame
    }
}
