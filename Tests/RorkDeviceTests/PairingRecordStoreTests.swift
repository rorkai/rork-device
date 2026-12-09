import Foundation
import XCTest
@testable import RorkDevice

final class PairingRecordStoreTests: XCTestCase {
    func testKeepsOneRecordPerDeviceAndRejectsIdentifiersThatLeaveTheDirectory() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PairingRecordStore(directory: directory)
        let record = try PairingRecord.parse(
            PropertyListSerialization.data(
                fromPropertyList: [
                    "UDID": "00008030-001A35E22EF8802E",
                    "HostID": "host-1",
                    "SystemBUID": "system-1",
                    "HostPrivateKey": Data([3]),
                ],
                format: .binary,
                options: 0
            )
        )

        XCTAssertNil(try store.record(for: record.udid))
        try store.save(record)
        XCTAssertEqual(try store.record(for: record.udid), record)
        try store.removeRecord(for: record.udid)
        XCTAssertNil(try store.record(for: record.udid))

        XCTAssertThrowsError(try store.record(for: "../device")) { error in
            XCTAssertEqual(
                error as? RorkDeviceError,
                .invalidInput(
                    "Device identifier ../device cannot name a pairing record file."
                )
            )
        }
    }
}
