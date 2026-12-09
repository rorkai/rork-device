#if !os(WASI)
import Foundation

/// rorkdevice's own copy of the Lockdown pairing records it establishes.
///
/// usbmux normally owns host pairing records. Apple Mobile Device Service on
/// Windows can refuse to store a record the device has just accepted, or can
/// refuse to return one for a while after storing it. Keeping a copy on the
/// host means such a refusal does not lose the pairing.
///
/// Each record lives in its own property-list file named after the device
/// identifier. Files are readable only by the current user and are replaced
/// atomically, so a reader never sees a partial record.
public struct HostPairingRecordStore: Sendable {
    /// Directory holding one record file per device.
    public let directory: URL

    /// Writes files with owner-only access and atomic replacement.
    private let storage: any RemotePairingIdentityStorage

    /// Creates a store that keeps its records in `directory`.
    ///
    /// The directory is created with owner-only access on the first save.
    ///
    /// - Parameter directory: Directory for the record files.
    public init(directory: URL) {
        self.init(
            directory: directory,
            storage: makeRemotePairingIdentityStorage()
        )
    }

    /// Creates a store with injectable file storage for failure tests.
    init(
        directory: URL,
        storage: any RemotePairingIdentityStorage
    ) {
        self.directory = directory
        self.storage = storage
    }

    /// Creates a store in the current user's application-data directory.
    ///
    /// The directory is `%LOCALAPPDATA%\rorkdevice\pairing-records` on
    /// Windows. Elsewhere it is `rorkdevice/pairing-records` in the
    /// application-support directory Foundation reports for the user, which
    /// on macOS is `~/Library/Application Support`. Local application data is
    /// used on Windows because records belong to this computer and should not
    /// roam with the user's profile.
    ///
    /// - Throws: An error when the host does not report a per-user
    ///   application-data directory.
    public static func currentUser() throws -> HostPairingRecordStore {
        HostPairingRecordStore(
            directory: try currentUserDataDirectory()
                .appendingPathComponent("rorkdevice", isDirectory: true)
                .appendingPathComponent("pairing-records", isDirectory: true)
        )
    }

    /// Returns the host copy for a device, or `nil` when there is none.
    ///
    /// An identifier that cannot name a record file never has a host copy.
    /// A file whose record belongs to a different device is ignored, which
    /// guards against case-insensitive file systems that map two identifiers
    /// to one file.
    ///
    /// - Parameter deviceIdentifier: Device UDID.
    /// - Returns: The stored record, or `nil` when none exists.
    /// - Throws: A file or pairing-record error when a record file exists but
    ///   cannot be read.
    public func record(
        for deviceIdentifier: String
    ) throws -> PairingRecord? {
        guard let url = recordURL(for: deviceIdentifier),
            storage.fileExists(at: url)
        else {
            return nil
        }
        let record = try PairingRecord.parse(storage.read(from: url))
        guard record.udid == deviceIdentifier else {
            return nil
        }
        return record
    }

    /// Stores a record as the host copy for its device.
    ///
    /// When the write fails, the previous copy for that device is removed
    /// before the error is thrown, because that older record would otherwise
    /// take precedence over the newer one usbmux may hold.
    ///
    /// - Parameter record: Pairing record whose `udid` names the file.
    /// - Throws: `RorkDeviceError.invalidInput` when the identifier cannot
    ///   name a file, or the file-system error that stopped the write.
    public func save(_ record: PairingRecord) throws {
        guard let url = recordURL(for: record.udid) else {
            throw RorkDeviceError.invalidInput(
                "Device identifier \(record.udid) cannot name a pairing-record file."
            )
        }
        do {
            try createDirectory()
            try storage.write(record.propertyListData(format: .xml), to: url)
        } catch {
            try? removeFile(at: url)
            throw error
        }
    }

    /// Removes the host copy for a device when one exists.
    ///
    /// - Parameter deviceIdentifier: Device UDID.
    /// - Throws: The file-system error that stopped the removal.
    public func removeRecord(for deviceIdentifier: String) throws {
        guard let url = recordURL(for: deviceIdentifier) else {
            return
        }
        try removeFile(at: url)
    }

    /// Returns the record file for an identifier, or `nil` when the
    /// identifier could name something outside the directory.
    ///
    /// Device identifiers are hexadecimal digits and hyphens. Allowing only
    /// letters, digits and hyphens keeps separators, dots and drive prefixes
    /// out of the file name.
    func recordURL(for deviceIdentifier: String) -> URL? {
        let allowed = deviceIdentifier.utf8.allSatisfy { byte in
            (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || byte == UInt8(ascii: "-")
        }
        guard allowed,
            !deviceIdentifier.isEmpty,
            deviceIdentifier.utf8.count <= 128
        else {
            return nil
        }
        return directory.appendingPathComponent(
            "\(deviceIdentifier).plist",
            isDirectory: false
        )
    }

    /// Creates the record directory, giving a new leaf owner-only access.
    private func createDirectory() throws {
        #if os(Windows)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        #else
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: 0o700)]
        )
        #endif
    }

    /// Deletes a file, treating one that is already gone as removed.
    private func removeFile(at url: URL) throws {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            guard storage.fileExists(at: url) else {
                return
            }
            throw error
        }
    }
}

/// Returns the per-user application-data directory for this host.
private func currentUserDataDirectory() throws -> URL {
    #if os(Windows)
    if let localAppData = ProcessInfo.processInfo
        .environment["LOCALAPPDATA"], !localAppData.isEmpty
    {
        return URL(fileURLWithPath: localAppData, isDirectory: true)
    }
    #endif
    return try FileManager.default.url(
        for: .applicationSupportDirectory,
        in: .userDomainMask,
        appropriateFor: nil,
        create: false
    )
}
#endif
