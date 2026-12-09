/// Host families whose conventional usbmux endpoints differ.
///
/// The family also decides how a usbmux result code reads, because usbmuxd
/// and Apple Mobile Device Service number their refusals differently.
enum USBMuxEndpointPlatform {
    /// Windows exposes its Apple device service through local TCP port 27015.
    case windows

    /// POSIX hosts expose usbmux through a Unix-domain socket.
    case posix

    /// Host family selected by the current Swift target.
    static var current: USBMuxEndpointPlatform {
        #if os(Windows)
        .windows
        #else
        .posix
        #endif
    }
}

extension USBMuxOperation {
    /// Win32 `ERROR_BAD_COMMAND`, which Apple Mobile Device Service answers
    /// to `ReadPairRecord` for several seconds after a record is saved.
    static let windowsBadCommandResult = 22

    /// Win32 `ERROR_FILE_NOT_FOUND`.
    static let windowsFileNotFoundResult = 2

    /// usbmuxd answers `ReadPairRecord` with this result when it stores no
    /// record for the device.
    static let readPairRecordMissingResult = 2

    /// usbmuxd answers `Connect` with this result when nothing on the device
    /// accepts a connection on the requested port.
    static let connectRefusedResult = 3

    /// Explains that the usbmux service on `platform` refused this request
    /// with `code`.
    ///
    /// Only meanings rorkdevice has seen, or that Microsoft documents for the
    /// Win32 codes, are named. Apple Mobile Device Service has been seen
    /// answering only the pairing-record requests with Win32 codes, so its
    /// `Connect` and `Listen` results keep just the number.
    func refusalDescription(
        code: Int,
        platform: USBMuxEndpointPlatform
    ) -> String {
        let service = platform == .windows ? "Apple Mobile Device Service" : "usbmuxd"
        let refusal = "\(service) refused to \(refusedAction)"
        switch platform {
        case .posix:
            guard let reason = usbmuxdReason(for: code) else {
                return "\(refusal) (code \(code))."
            }
            return "\(refusal) because \(reason) (code \(code))."
        case .windows:
            guard isPairRecordRequest else {
                return "\(refusal) (code \(code))."
            }
            guard let name = Self.win32ErrorName(for: code) else {
                return "\(refusal) (Windows error code \(code))."
            }
            if self == .savePairRecord, code == Self.pairRecordAlreadyExistsResult {
                return "\(refusal) because it already stores one (Windows error \(name), code \(code))."
            }
            let summary = "\(refusal) (Windows error \(name), code \(code))."
            guard self == .readPairRecord, code == Self.windowsBadCommandResult else {
                return summary
            }
            return summary + " The service gives this answer for several seconds after a pairing record is saved."
        }
    }

    private var refusedAction: String {
        switch self {
        case .connect:
            return "connect to the device"
        case .listen:
            return "report devices attaching and detaching"
        case .readPairRecord:
            return "read the pairing record for this device"
        case .savePairRecord:
            return "save the pairing record for this device"
        case .deletePairRecord:
            return "delete the pairing record for this device"
        }
    }

    private var isPairRecordRequest: Bool {
        switch self {
        case .readPairRecord, .savePairRecord, .deletePairRecord:
            return true
        case .connect, .listen:
            return false
        }
    }

    /// Reasons rorkdevice has seen usbmuxd on macOS give for these results.
    private func usbmuxdReason(for code: Int) -> String? {
        switch (self, code) {
        case (.connect, Self.connectBadDeviceResult):
            return "the device is no longer attached"
        case (.connect, Self.connectRefusedResult):
            return "the device refused a connection on the requested port"
        case (.readPairRecord, Self.readPairRecordMissingResult):
            return "it stores none"
        default:
            return nil
        }
    }

    private static func win32ErrorName(for code: Int) -> String? {
        switch code {
        case windowsFileNotFoundResult:
            return "ERROR_FILE_NOT_FOUND"
        case windowsBadCommandResult:
            return "ERROR_BAD_COMMAND"
        case pairRecordAlreadyExistsResult:
            return "ERROR_ALREADY_EXISTS"
        default:
            return nil
        }
    }
}
