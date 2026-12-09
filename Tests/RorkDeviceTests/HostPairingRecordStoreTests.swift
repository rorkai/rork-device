import Foundation
import XCTest
@testable import RorkDevice

final class HostPairingRecordStoreTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var directory: URL {
        root.appendingPathComponent("records", isDirectory: true)
    }

    func testSavesAndReadsRecordWithOwnerOnlyAccess() throws {
        let store = HostPairingRecordStore(directory: directory)
        let record = try hostCopyTestRecord(hostID: "host-new")

        try store.save(record)

        XCTAssertEqual(try store.record(for: "fake-device-1"), record)
        let file = directory.appendingPathComponent("fake-device-1.plist")
        #if os(Windows)
        XCTAssertTrue(
            try windowsIdentityFileHasCurrentUserOnlyAccess(at: file)
        )
        #else
        XCTAssertEqual(try posixMode(of: file), 0o600)
        XCTAssertEqual(try posixMode(of: directory), 0o700)
        #endif
    }

    func testSaveReplacesTheEarlierRecord() throws {
        let store = HostPairingRecordStore(directory: directory)
        try store.save(try hostCopyTestRecord(hostID: "host-old"))

        try store.save(try hostCopyTestRecord(hostID: "host-new"))

        XCTAssertEqual(
            try store.record(for: "fake-device-1")?.hostID,
            "host-new"
        )
    }

    #if !os(Windows)
    func testReplacementIsOwnerOnlyEvenWhenEarlierFileWasNot() throws {
        let store = HostPairingRecordStore(directory: directory)
        try store.save(try hostCopyTestRecord(hostID: "host-old"))
        let file = directory.appendingPathComponent("fake-device-1.plist")
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o644)],
            ofItemAtPath: file.path
        )

        try store.save(try hostCopyTestRecord(hostID: "host-new"))

        XCTAssertEqual(try posixMode(of: file), 0o600)
        XCTAssertEqual(
            try store.record(for: "fake-device-1")?.hostID,
            "host-new"
        )
    }
    #endif

    func testReturnsNilWithoutRecord() throws {
        let store = HostPairingRecordStore(directory: directory)

        XCTAssertNil(try store.record(for: "fake-device-1"))
    }

    func testFailedWriteRemovesTheEarlierRecord() throws {
        try HostPairingRecordStore(directory: directory)
            .save(try hostCopyTestRecord(hostID: "host-old"))
        let store = HostPairingRecordStore(
            directory: directory,
            storage: FailingWriteStorage()
        )

        XCTAssertThrowsError(
            try store.save(try hostCopyTestRecord(hostID: "host-new"))
        )

        XCTAssertNil(try store.record(for: "fake-device-1"))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: directory
                    .appendingPathComponent("fake-device-1.plist").path
            )
        )
    }

    func testRemovesRecordAndToleratesMissingOne() throws {
        let store = HostPairingRecordStore(directory: directory)
        try store.save(try hostCopyTestRecord(hostID: "host-1"))

        try store.removeRecord(for: "fake-device-1")
        try store.removeRecord(for: "fake-device-1")

        XCTAssertNil(try store.record(for: "fake-device-1"))
    }

    func testIgnoresRecordThatBelongsToAnotherDevice() throws {
        let store = HostPairingRecordStore(directory: directory)
        try store.save(try hostCopyTestRecord(hostID: "host-1"))
        try FileManager.default.copyItem(
            at: directory.appendingPathComponent("fake-device-1.plist"),
            to: directory.appendingPathComponent("other-device.plist")
        )

        XCTAssertNil(try store.record(for: "other-device"))
    }

    func testIdentifiersCannotNameFilesOutsideTheDirectory() throws {
        let store = HostPairingRecordStore(directory: directory)
        let escaping = [
            "",
            ".",
            "..",
            "../outside",
            "a/b",
            "a\\b",
            "C:outside",
            "outside.plist",
            "fake device",
            "device\u{0}",
            "déviсe",
            String(repeating: "a", count: 129),
        ]
        // A record outside the directory must stay invisible to lookups.
        try Data("not a record".utf8).write(
            to: root.appendingPathComponent("outside.plist")
        )

        for identifier in escaping {
            XCTAssertNil(store.recordURL(for: identifier), identifier)
            XCTAssertNil(try store.record(for: identifier), identifier)
            XCTAssertNoThrow(try store.removeRecord(for: identifier))
            // Some identifiers cannot even form a record to save.
            guard
                let record = try? hostCopyTestRecord(
                    hostID: "host-1",
                    udid: identifier
                )
            else {
                continue
            }
            XCTAssertThrowsError(try store.save(record)) { error in
                XCTAssertEqual(
                    error as? RorkDeviceError,
                    .invalidInput(
                        "Device identifier \(identifier) cannot name a pairing-record file."
                    )
                )
            }
        }
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: root.path)
                .sorted(),
            ["outside.plist"]
        )
        XCTAssertEqual(
            store.recordURL(for: "00008140-00080C360CF3001C")?
                .lastPathComponent,
            "00008140-00080C360CF3001C.plist"
        )
    }

    func testCurrentUserStoreLivesInApplicationData() throws {
        let store = try HostPairingRecordStore.currentUser()

        XCTAssertEqual(store.directory.lastPathComponent, "pairing-records")
        XCTAssertEqual(
            store.directory.deletingLastPathComponent().lastPathComponent,
            "rorkdevice"
        )
    }
}

/// Builds a minimal record whose identity fields tests can tell apart.
func hostCopyTestRecord(
    hostID: String,
    udid: String = "fake-device-1"
) throws -> PairingRecord {
    try PairingRecord.parse(
        PropertyListSerialization.data(
            fromPropertyList: [
                "UDID": udid,
                "HostID": hostID,
                "SystemBUID": "system-1",
                "DeviceCertificate": Data([1]),
                "HostCertificate": Data([2]),
                "HostPrivateKey": Data([3]),
                "RootCertificate": Data([4]),
                "RootPrivateKey": Data([5]),
            ],
            format: .xml,
            options: 0
        )
    )
}

/// Storage that reads real files but fails every write, like a full disk.
struct FailingWriteStorage: RemotePairingIdentityStorage {
    private let files = makeRemotePairingIdentityStorage()

    func fileExists(at url: URL) -> Bool {
        files.fileExists(at: url)
    }

    func read(from url: URL) throws -> Data {
        try files.read(from: url)
    }

    func write(_: Data, to _: URL) throws {
        throw CocoaError(.fileWriteOutOfSpace)
    }

    func createIfAbsent(_: Data, at _: URL) throws -> Bool {
        throw CocoaError(.fileWriteOutOfSpace)
    }
}

#if !os(Windows)
/// Returns the permission bits of a file or directory.
private func posixMode(of url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return try XCTUnwrap(attributes[.posixPermissions] as? NSNumber).intValue
        & 0o777
}
#endif
