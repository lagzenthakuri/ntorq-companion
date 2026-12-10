import CoreBluetooth
import NtorqProtocol

/// The only code in the app allowed to send anything to the cluster.
///
/// It can only send an `Outbound` message. Every send asks the dashboard to confirm
/// (write with response), so `ScooterLink` learns whether each message was accepted.
/// CI checks that this is the single file that sends, that it sends from one place, and
/// that the bytes always come from `Outbound`.
struct ClusterWriter {
    let peripheral: CBPeripheral
    let characteristic: CBCharacteristic

    /// Sends one message and returns the bytes. The result arrives in `didWriteValueFor`.
    func send(_ message: Outbound) -> [UInt8] {
        let frame = message.bytes
        peripheral.writeValue(Data(frame), for: characteristic, type: .withResponse)
        return frame
    }
}
