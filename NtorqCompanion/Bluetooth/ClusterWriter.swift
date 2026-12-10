import CoreBluetooth
import NtorqProtocol

/// The only code in the app allowed to send anything to the cluster.
///
/// Task 003: it can send the keepalive and nothing else. CI checks that this is the
/// single file that sends, that it sends in exactly one place, and that it only
/// sends `Keepalive.build` output.
struct ClusterWriter {
    let peripheral: CBPeripheral
    let characteristic: CBCharacteristic

    /// Sends one keepalive. Returns the bytes sent, or nil when iOS's send buffer is full.
    func sendKeepalive(date: Date = Date()) -> [UInt8]? {
        let frame = Keepalive.build(date: date)
        let noResponse = characteristic.properties.contains(.writeWithoutResponse)
        if noResponse, !peripheral.canSendWriteWithoutResponse { return nil }
        peripheral.writeValue(Data(frame), for: characteristic,
                              type: noResponse ? .withoutResponse : .withResponse)
        return frame
    }
}
