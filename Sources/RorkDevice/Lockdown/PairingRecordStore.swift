import Foundation

/// Keeps a host copy of the Lockdown pairing records this package accepts.
///
/// usbmux owns the shared pairing-record store, but the Windows Apple Mobile
/// Device Service can refuse to save a record the device has just accepted,
/// or refuse to read back one it has just saved. A copy in a directory this
/// package owns lets later sessions authenticate without depending on that
/// service. Each record is one property list named after its device UDID and
/// readable only by the current user, because it holds the host private keys.
public struct PairingRecordStore: Sendable {
    /// Directory holding one property list per device.
    public let directory: URL

    /// Default directory used by the command-line client.
    public static let defaultDirectory: URL = {
        let root = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return root.appendingPathComponent(
            "rork-device/PairingRecords",
            isDirectory: true
        )
    }()

    /// Creates a store rooted at `directory`, which is created on first save.
    ///
    /// - Parameter directory: Directory for the per-device property lists.
    public init(
        directory: URL = PairingRecordStore.defaultDirectory
    ) {
        self.directory = directory
    }

    /// Returns the stored record for a device, or `nil` when none is stored.
    ///
    /// - Parameter deviceIdentifier: Device UDID the record was saved under.
    /// - Throws: `RorkDeviceError.invalidInput` for an identifier that cannot
    ///   name a file, `RorkDeviceError.invalidPairingRecord` when the stored
    ///   record is malformed or belongs to another device, or a file error.
    public func record(
        for deviceIdentifier: String
    ) throws -> PairingRecord? {
        let url = try fileURL(for: deviceIdentifier)
        let storage = makeRemotePairingIdentityStorage()
        guard storage.fileExists(at: url) else {
            return nil
        }
        let record = try PairingRecord.parse(storage.read(from: url))
        guard record.udid == deviceIdentifier else {
            throw RorkDeviceError.invalidPairingRecord(
                "Stored pairing record UDID does not match the requested device."
            )
        }
        return record
    }

    /// Stores `record` under its UDID, replacing any earlier copy atomically.
    ///
    /// - Parameter record: Complete pairing material accepted by the device.
    /// - Throws: `RorkDeviceError.invalidInput` for a UDID that cannot name a
    ///   file, or a serialization or file error.
    public func save(_ record: PairingRecord) throws {
        let url = try fileURL(for: record.udid)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try makeRemotePairingIdentityStorage().write(
            record.propertyListData(format: .binary),
            to: url
        )
    }

    /// Deletes the stored record for a device when one exists.
    ///
    /// - Parameter deviceIdentifier: Device UDID the record was saved under.
    /// - Throws: `RorkDeviceError.invalidInput` for an identifier that cannot
    ///   name a file, or a file error other than the record being absent.
    public func removeRecord(for deviceIdentifier: String) throws {
        let url = try fileURL(for: deviceIdentifier)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        try FileManager.default.removeItem(at: url)
    }

    /// Maps a UDID to its file, rejecting anything that could leave the
    /// directory.
    private func fileURL(for deviceIdentifier: String) throws -> URL {
        let allowed = CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: "-")
        )
        guard
            !deviceIdentifier.isEmpty,
            deviceIdentifier.unicodeScalars.allSatisfy({
                $0.isASCII && allowed.contains($0)
            })
        else {
            throw RorkDeviceError.invalidInput(
                "Device identifier \(deviceIdentifier) cannot name a pairing record file."
            )
        }
        return directory.appendingPathComponent(
            "\(deviceIdentifier).plist",
            isDirectory: false
        )
    }
}
