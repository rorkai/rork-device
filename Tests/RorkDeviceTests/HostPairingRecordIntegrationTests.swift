import Foundation
import XCTest
@testable import RorkDevice

/// Pairing and lookup through a usbmux daemon that behaves like Apple Mobile
/// Device Service on Windows, with and without rorkdevice's host copy.
final class HostPairingRecordIntegrationTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var store: HostPairingRecordStore {
        HostPairingRecordStore(directory: directory)
    }

    func testPairingSucceedsWhenUSBMuxRefusesRecordAndHostCopyHoldsIt() async throws {
        let daemon = try acceptingDaemon(
            savePairingRecordStatus: 22,
            pairingRecordStatus: 22
        )
        defer { daemon.stop() }
        let client = deviceClient(daemon, store: store)
        let progress = EventRecorder<DevicePairingProgress>()

        let accepted = try await pair(client) { progress.append($0) }

        XCTAssertEqual(
            progress.values,
            [
                .savingPairingRecord,
                .usbmuxPairingRecordNotSaved(
                    RorkDeviceFailure(
                        RorkDeviceError.usbmuxResult(
                            operation: .savePairRecord,
                            code: 22
                        )
                    )
                ),
            ]
        )
        guard case .usbmuxPairingRecordNotSaved(let failure) =
            progress.values.last
        else {
            return XCTFail("The usbmux refusal was not reported.")
        }
        XCTAssertEqual(failure.details?.status, 22)
        XCTAssertEqual(try store.record(for: "fake-device-1"), accepted)
        let found = try await client.pairingRecord(for: "fake-device-1")
        XCTAssertEqual(found, accepted)
    }

    func testPairingFailsWithoutHostCopyWhenUSBMuxRefusesRecord() async throws {
        let daemon = try acceptingDaemon(savePairingRecordStatus: 22)
        defer { daemon.stop() }
        let client = deviceClient(daemon, store: nil)

        await XCTAssertThrowsErrorAsync({
            _ = try await self.pair(client)
        }) { error in
            XCTAssertEqual(
                error as? RorkDeviceError,
                .usbmuxResult(operation: .savePairRecord, code: 22)
            )
        }
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: directory.path)
        )
    }

    func testPairingReplacesRecordUSBMuxAlreadyStores() async throws {
        let daemon = try acceptingDaemon(
            savePairingRecordStatuses: [
                USBMuxOperation.pairRecordAlreadyExistsResult
            ]
        )
        defer { daemon.stop() }
        let client = deviceClient(daemon, store: store)
        let progress = EventRecorder<DevicePairingProgress>()

        let accepted = try await pair(client) { progress.append($0) }

        XCTAssertEqual(progress.values, [.savingPairingRecord])
        XCTAssertEqual(
            daemon.pairRecordRequests,
            ["SavePairRecord", "DeletePairRecord", "SavePairRecord"]
        )
        XCTAssertEqual(
            try PairingRecord.parse(
                XCTUnwrap(daemon.savedPairingRecordData)
            ),
            accepted
        )
        XCTAssertEqual(try store.record(for: "fake-device-1"), accepted)
    }

    func testPairingSucceedsThroughUSBMuxWhenHostCopyCannotBeWritten() async throws {
        try store.save(try hostCopyTestRecord(hostID: "host-old"))
        let daemon = try acceptingDaemon()
        defer { daemon.stop() }
        let client = deviceClient(
            daemon,
            store: HostPairingRecordStore(
                directory: directory,
                storage: FailingWriteStorage()
            )
        )
        let progress = EventRecorder<DevicePairingProgress>()

        let accepted = try await pair(client) { progress.append($0) }

        XCTAssertEqual(progress.values.count, 2)
        guard case .hostPairingRecordNotSaved = progress.values.last else {
            return XCTFail("The host-copy failure was not reported.")
        }
        XCTAssertEqual(
            try PairingRecord.parse(
                XCTUnwrap(daemon.savedPairingRecordData)
            ),
            accepted
        )
        // The older copy must not shadow the record usbmux now holds.
        XCTAssertNil(try store.record(for: "fake-device-1"))
    }

    #if !os(Windows)
    func testPairingFailsWhenOlderHostCopyCanBeNeitherReplacedNorRemoved() async throws {
        try store.save(try hostCopyTestRecord(hostID: "host-old"))
        // A read-only directory refuses both the new file and the removal.
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o500)],
            ofItemAtPath: directory.path
        )
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: NSNumber(value: 0o700)],
                ofItemAtPath: directory.path
            )
        }
        let daemon = try acceptingDaemon()
        defer { daemon.stop() }
        let client = deviceClient(daemon, store: store)
        let progress = EventRecorder<DevicePairingProgress>()
        let path = directory.appendingPathComponent("fake-device-1.plist").path

        await XCTAssertThrowsErrorAsync({
            _ = try await self.pair(client) { progress.append($0) }
        }) { error in
            XCTAssertEqual(
                error as? RorkDeviceError,
                .invalidPairingRecord(
                    "The device accepted the pairing and usbmux stored it, but rorkdevice could not replace or remove its older copy at \(path). Delete that file so later commands use the new record."
                )
            )
        }
        guard case .hostPairingRecordNotSaved = progress.values.last else {
            return XCTFail("The host-copy failure was not reported.")
        }
        XCTAssertNotNil(daemon.savedPairingRecordData)
        XCTAssertEqual(
            try store.record(for: "fake-device-1")?.hostID,
            "host-old"
        )
    }
    #endif

    func testPairingFailsWhenNeitherCopyCanBeSaved() async throws {
        let daemon = try acceptingDaemon(savePairingRecordStatus: 22)
        defer { daemon.stop() }
        let client = deviceClient(
            daemon,
            store: HostPairingRecordStore(
                directory: directory,
                storage: FailingWriteStorage()
            )
        )

        await XCTAssertThrowsErrorAsync({
            _ = try await self.pair(client)
        }) { error in
            XCTAssertEqual(
                error as? RorkDeviceError,
                .usbmuxResult(operation: .savePairRecord, code: 22)
            )
        }
    }

    func testLookupPrefersHostCopyOverOlderUSBMuxRecord() async throws {
        let daemon = try FakeUSBMuxDaemon(
            pairingRecordData: try hostCopyTestRecord(hostID: "host-old")
                .propertyListData(format: .binary)
        )
        defer { daemon.stop() }
        try store.save(try hostCopyTestRecord(hostID: "host-new"))

        let withStore = try await deviceClient(daemon, store: store)
            .pairingRecord(for: "fake-device-1")
        let withoutStore = try await deviceClient(daemon, store: nil)
            .pairingRecord(for: "fake-device-1")

        XCTAssertEqual(withStore.hostID, "host-new")
        XCTAssertEqual(withoutStore.hostID, "host-old")
    }

    func testLookupUsesUSBMuxForDeviceWithoutHostCopy() async throws {
        let daemon = try FakeUSBMuxDaemon(
            pairingRecordData: try hostCopyTestRecord(hostID: "host-usbmux")
                .propertyListData(format: .binary)
        )
        defer { daemon.stop() }

        let record = try await deviceClient(daemon, store: store)
            .pairingRecord(for: "fake-device-1")

        XCTAssertEqual(record.hostID, "host-usbmux")
        XCTAssertEqual(daemon.pairRecordRequests, ["ReadPairRecord"])
    }

    func testLookupFallsBackToUSBMuxWhenHostCopyIsUnreadable() async throws {
        let daemon = try FakeUSBMuxDaemon(
            pairingRecordData: try hostCopyTestRecord(hostID: "host-usbmux")
                .propertyListData(format: .binary)
        )
        defer { daemon.stop() }
        try writeCorruptHostCopy()

        let record = try await deviceClient(daemon, store: store)
            .pairingRecord(for: "fake-device-1")

        XCTAssertEqual(record.hostID, "host-usbmux")
    }

    func testLookupReportsUnreadableHostCopyWhenUSBMuxHasNoRecord() async throws {
        let daemon = try FakeUSBMuxDaemon(
            pairingRecordData: Data(),
            pairingRecordStatus: 22
        )
        defer { daemon.stop() }
        try writeCorruptHostCopy()

        await XCTAssertThrowsErrorAsync({
            _ = try await self.deviceClient(daemon, store: self.store)
                .pairingRecord(for: "fake-device-1")
        }) { error in
            XCTAssertNotEqual(
                error as? RorkDeviceError,
                .usbmuxResult(operation: .readPairRecord, code: 22)
            )
        }
    }

    func testUnpairRevokesHostCopyIdentityAndRemovesBothRecords() async throws {
        let daemon = try FakeUSBMuxDaemon(
            pairingRecordData: try hostCopyTestRecord(hostID: "host-old")
                .propertyListData(format: .binary)
        )
        defer { daemon.stop() }
        try store.save(try hostCopyTestRecord(hostID: "host-new"))
        let client = deviceClient(daemon, store: store)
        let devices = try await client.discoverDevices()
        let device = try XCTUnwrap(devices.first)

        try await client.unpair(from: device)

        XCTAssertEqual(daemon.unpairedHostIdentifier, "host-new")
        XCTAssertEqual(
            daemon.removedPairingRecordIdentifier,
            "fake-device-1"
        )
        XCTAssertNil(try store.record(for: "fake-device-1"))
    }

    func testUnpairRemovesHostCopyEvenWhenUSBMuxRemovalFails() async throws {
        let daemon = try FakeUSBMuxDaemon(removePairingRecordStatus: 22)
        defer { daemon.stop() }
        try store.save(try hostCopyTestRecord(hostID: "host-new"))
        let client = deviceClient(daemon, store: store)
        let devices = try await client.discoverDevices()
        let device = try XCTUnwrap(devices.first)

        await XCTAssertThrowsErrorAsync({
            try await client.unpair(from: device)
        }) { error in
            XCTAssertEqual(
                error as? RorkDeviceError,
                .usbmuxResult(operation: .deletePairRecord, code: 22)
            )
        }
        XCTAssertEqual(daemon.unpairedHostIdentifier, "host-new")
        XCTAssertNil(try store.record(for: "fake-device-1"))
    }

    /// Starts a daemon whose device accepts the first Pair request.
    private func acceptingDaemon(
        savePairingRecordStatus: Int = 0,
        savePairingRecordStatuses: [Int] = [],
        pairingRecordStatus: Int? = nil
    ) throws -> FakeUSBMuxDaemon {
        try FakeUSBMuxDaemon(
            pairingRecordData: pairingRecordStatus.map { _ in Data() },
            pairingRecordStatus: pairingRecordStatus,
            savePairingRecordStatus: savePairingRecordStatus,
            savePairingRecordStatuses: savePairingRecordStatuses,
            pairingResponses: [
                [
                    "Request": "Pair",
                    "EscrowBag": Data([7, 8, 9]),
                ]
            ]
        )
    }

    private func deviceClient(
        _ daemon: FakeUSBMuxDaemon,
        store: HostPairingRecordStore?
    ) -> DeviceClient {
        DeviceClient(
            usbmuxClient: USBMuxClient(host: "127.0.0.1", port: daemon.port),
            hostPairingRecordStore: store
        )
    }

    private func pair(
        _ client: DeviceClient,
        onProgress: (@Sendable (DevicePairingProgress) -> Void)? = nil
    ) async throws -> PairingRecord {
        let devices = try await client.discoverDevices()
        let device = try XCTUnwrap(devices.first)
        return try await client.pair(
            with: device,
            trustTimeout: .seconds(1),
            retryInterval: .milliseconds(1),
            onProgress: onProgress
        )
    }

    private func writeCorruptHostCopy() throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try Data("not a property list".utf8).write(
            to: directory.appendingPathComponent("fake-device-1.plist")
        )
    }
}
