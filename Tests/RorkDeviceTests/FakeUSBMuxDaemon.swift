import Foundation
import NIOCore

@testable import RorkDevice

/// Thread-safe socket daemon used to exercise usbmux and Lockdown workflows.
///
/// Each accepted channel owns its protocol state. Immutable fixtures never
/// change after initialization, while the lock protects the server, lifecycle
/// flags, and recorded requests shared with test assertions.
final class FakeUSBMuxDaemon: @unchecked Sendable {
    /// Optional listener removed after idempotent shutdown.
    private var server: NIOTestServer?

    /// Whether Lockdown replies request an encrypted session.
    private let secureLockdown: Bool

    /// Service names whose start replies require TLS.
    private let secureServices: Set<String>

    /// Devices returned by usbmux discovery.
    private let devices: [USBMuxDevice]

    /// Attachment events delivered after a Listen request.
    private let deviceEvents: [USBMuxDeviceEvent]

    /// Result returned after the Listen request is accepted.
    private let listenResponse: [String: Any]

    /// Optional pairing record returned by usbmux.
    private let pairingRecordData: Data?

    /// Host identity advertised by usbmux.
    private let systemBUID: String

    /// Device public key returned by Lockdown.
    private let devicePublicKey: Data

    /// Wi-Fi address returned by Lockdown device information.
    private let wiFiMACAddress: String

    /// Lockdown response returned after recording an Unpair request.
    ///
    /// Tests inject failures here to verify that host credentials are retained
    /// when the device does not confirm trust removal.
    private let unpairingResponse: [String: Any]

    /// Optional usbmux result code included with a pairing-record response.
    private let pairingRecordStatus: Int?

    /// Optional usbmux result code returned after saving a pairing record.
    private let savePairingRecordStatus: Int

    /// Result codes answered to the first saves, in order, before
    /// `savePairingRecordStatus` applies.
    private var savePairingRecordStatuses: [Int]

    /// usbmux result code returned after removing a pairing record.
    ///
    /// Zero represents success. Nonzero values exercise error propagation from
    /// the host-record cleanup stage.
    private let removePairingRecordStatus: Int

    /// Result the daemon answers `Connect` with. A non-zero result refuses
    /// the connection.
    private let connectStatus: Int

    /// Keeps a Listen socket readable until the client closes it.
    private let keepListenOpenAfterEvents: Bool

    /// Serializes lifecycle state and all assertion records.
    private let lock = NSLock()

    /// Whether listener shutdown has already run.
    private var stopped = false

    /// Whether a Listen request reached the fake daemon.
    private var _listenConnectionOpen = false

    /// Whether the client closed the long-lived Listen socket.
    private var _listenPeerClosed = false

    /// Service ports requested through usbmux Connect.
    private var _connectedPorts: [UInt16] = []

    /// AFC operation codes observed by the fixture.
    private var _afcOperations: [UInt64] = []

    /// Package paths sent to InstallationProxy.
    private var _installedPackagePaths: [String] = []

    /// MISAgent message types observed by the fixture.
    private var _misagentMessageTypes: [String] = []

    /// Services started with escrow-bag authorization.
    private var _servicesStartedWithEscrow: [String] = []

    /// Heartbeat command names answered by the fixture.
    private var _heartbeatReplies: [String] = []

    /// HouseArrest command and identifier pairs.
    private var _houseArrestRequests: [[String: String]] = []

    /// Last pairing record saved through usbmux.
    private var _savedPairingRecordData: Data?

    /// Pairing-record identifier from the most recent save.
    private var _savedPairingRecordIdentifier: String?

    /// Active usbmux device identifier from the most recent save.
    private var _savedPairingRecordDeviceID: UInt32?

    /// Device identifier from the most recent DeletePairRecord request.
    private var _removedPairingRecordIdentifier: String?

    /// Host identifier from the most recent Lockdown Unpair request.
    private var _unpairedHostIdentifier: String?

    /// Pairing responses returned in order for retry tests.
    private var pairingResponses: [[String: Any]]

    /// Number of Lockdown pairing attempts observed.
    private var _pairingAttemptCount = 0

    /// Pair-record request types in the order the daemon received them.
    private var _pairRecordRequests: [String] = []

    /// Ephemeral listener port, or zero after shutdown.
    var port: UInt16 {
        lock.withLock { server?.port ?? 0 }
    }

    /// Snapshot of service ports requested through usbmux Connect.
    var connectedPorts: [UInt16] {
        lock.lock()
        defer { lock.unlock() }
        return _connectedPorts
    }

    /// True after the fake daemon receives a Listen request.
    var listenConnectionOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _listenConnectionOpen
    }

    /// True after the client closes a held-open Listen connection.
    var listenPeerClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _listenPeerClosed
    }

    /// Snapshot of AFC operation codes observed by the fixture.
    var afcOperations: [UInt64] {
        lock.lock()
        defer { lock.unlock() }
        return _afcOperations
    }

    /// Snapshot of package paths sent to InstallationProxy.
    var installedPackagePaths: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _installedPackagePaths
    }

    /// Snapshot of MISAgent message types observed by the fixture.
    var misagentMessageTypes: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _misagentMessageTypes
    }

    /// Snapshot of services started with escrow-bag authorization.
    var servicesStartedWithEscrow: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _servicesStartedWithEscrow
    }

    /// Snapshot of heartbeat commands answered by the fixture.
    var heartbeatReplies: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _heartbeatReplies
    }

    /// Snapshot of HouseArrest requests observed by the fixture.
    var houseArrestRequests: [[String: String]] {
        lock.lock()
        defer { lock.unlock() }
        return _houseArrestRequests
    }

    /// Pairing-record bytes from the most recent save.
    var savedPairingRecordData: Data? {
        lock.lock()
        defer { lock.unlock() }
        return _savedPairingRecordData
    }

    /// Pairing-record identifier from the most recent save.
    var savedPairingRecordIdentifier: String? {
        lock.lock()
        defer { lock.unlock() }
        return _savedPairingRecordIdentifier
    }

    /// Active usbmux attachment associated with the saved pairing record.
    var savedPairingRecordDeviceID: UInt32? {
        lock.lock()
        defer { lock.unlock() }
        return _savedPairingRecordDeviceID
    }

    /// Device identifier whose host pairing record was removed.
    var removedPairingRecordIdentifier: String? {
        lock.lock()
        defer { lock.unlock() }
        return _removedPairingRecordIdentifier
    }

    /// Host identifier whose device-side trust was revoked.
    var unpairedHostIdentifier: String? {
        lock.lock()
        defer { lock.unlock() }
        return _unpairedHostIdentifier
    }

    /// Number of Lockdown pairing attempts observed.
    var pairingAttemptCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _pairingAttemptCount
    }

    /// Pair-record request types in the order the daemon received them.
    var pairRecordRequests: [String] {
        lock.withLock { _pairRecordRequests }
    }

    /// Starts a loopback daemon with injectable protocol responses and records.
    init(
        secureLockdown: Bool = false,
        secureServices: Set<String> = [],
        devices: [USBMuxDevice] = [
            USBMuxDevice(
                deviceID: 1,
                serialNumber: "fake-device-1",
                properties: ["ConnectionType": "USB"]
            )
        ],
        deviceEvents: [USBMuxDeviceEvent] = [],
        listenResponse: [String: Any] = ["Number": 0],
        pairingRecordData: Data? = nil,
        pairingRecordStatus: Int? = nil,
        systemBUID: String = "fake-system-buid",
        savePairingRecordStatus: Int = 0,
        savePairingRecordStatuses: [Int] = [],
        removePairingRecordStatus: Int = 0,
        connectStatus: Int = 0,
        devicePublicKey: Data = testDevicePublicKeyPEM,
        wiFiMACAddress: String = "00:11:22:33:44:55",
        pairingResponses: [[String: Any]] = [],
        unpairingResponse: [String: Any] = [
            "Request": "Unpair"
        ],
        keepListenOpenAfterEvents: Bool = false
    ) throws {
        self.secureLockdown = secureLockdown
        self.secureServices = secureServices
        self.devices = devices
        self.deviceEvents = deviceEvents
        self.listenResponse = listenResponse
        self.pairingRecordData = pairingRecordData
        self.pairingRecordStatus = pairingRecordStatus
        self.systemBUID = systemBUID
        self.savePairingRecordStatus = savePairingRecordStatus
        self.savePairingRecordStatuses = savePairingRecordStatuses
        self.removePairingRecordStatus = removePairingRecordStatus
        self.connectStatus = connectStatus
        self.devicePublicKey = devicePublicKey
        self.wiFiMACAddress = wiFiMACAddress
        self.pairingResponses = pairingResponses
        self.unpairingResponse = unpairingResponse
        self.keepListenOpenAfterEvents = keepListenOpenAfterEvents
        server = try NIOTestServer { [weak self] channel in
            guard let self else {
                return channel.eventLoop.makeSucceededVoidFuture()
            }
            return channel.pipeline.addHandler(
                ClientHandler(daemon: self)
            )
        }
    }

    deinit {
        stop()
    }

    /// Tears down the listener once and clears its published port.
    func stop() {
        let serverToStop: NIOTestServer? = lock.withLock {
            guard !stopped else {
                return nil
            }
            stopped = true
            let server = self.server
            self.server = nil
            return server
        }
        serverToStop?.stop()
    }

    /// Records that a client established the long-lived Listen connection.
    private func recordListenConnectionOpen() {
        lock.lock()
        _listenConnectionOpen = true
        lock.unlock()
    }

    /// Records that the client closed the long-lived Listen connection.
    private func recordListenPeerClosed() {
        lock.lock()
        _listenPeerClosed = true
        lock.unlock()
    }

    /// Connection-local protocol state machine for one accepted client.
    private final class ClientHandler:
        ChannelInboundHandler,
        @unchecked Sendable
    {
        /// Inbound data arrives as NIO byte buffers.
        typealias InboundIn = ByteBuffer

        /// Outbound protocol frames are written as NIO byte buffers.
        typealias OutboundOut = ByteBuffer

        /// Framing parser active for the current connection phase.
        private enum State {
            /// Parses length-prefixed usbmux packets.
            case usbmux

            /// Holds a Listen connection open after event delivery.
            case listen

            /// Parses Lockdown property-list frames.
            case lockdown

            /// Parses Apple File Conduit packets.
            case afc

            /// Parses InstallationProxy property-list frames.
            case installationProxy

            /// Parses MISAgent property-list frames.
            case misagent

            /// Parses Heartbeat property-list frames.
            case heartbeat

            /// Parses HouseArrest property-list frames.
            case houseArrest

            /// Ignores input after intentional closure.
            case closed
        }

        /// Shared fixture configuration and assertion records.
        private let daemon: FakeUSBMuxDaemon

        /// Current protocol parser for inbound byte dispatch.
        private var state = State.usbmux

        /// Partial frames retained until their complete payload arrives.
        private var inbound = ByteBuffer()

        /// Binds the connection-local handler to shared daemon state.
        init(daemon: FakeUSBMuxDaemon) {
            self.daemon = daemon
        }

        /// Appends inbound bytes and drains every complete buffered message.
        func channelRead(
            context: ChannelHandlerContext,
            data: NIOAny
        ) {
            var bytes = unwrapInboundIn(data)
            inbound.writeBuffer(&bytes)
            while processNextMessage(context: context) {}
        }

        /// Records Listen peer closure before propagating inactivity.
        func channelInactive(context: ChannelHandlerContext) {
            if state == .listen {
                daemon.recordListenPeerClosed()
            }
            context.fireChannelInactive()
        }

        /// Marks the handler closed and tears down a failed channel.
        func errorCaught(
            context: ChannelHandlerContext,
            error _: Error
        ) {
            state = .closed
            context.close(promise: nil)
        }

        /// Dispatches one message through the parser for the active phase.
        ///
        /// The return value is `true` when another complete message may already
        /// be buffered.
        private func processNextMessage(
            context: ChannelHandlerContext
        ) -> Bool {
            switch state {
            case .usbmux:
                return processUSBMuxRequest(context: context)
            case .lockdown:
                return processLockdownRequest(context: context)
            case .afc:
                return processAFCRequest(context: context)
            case .installationProxy:
                return processInstallationProxyRequest(context: context)
            case .misagent:
                return processMISAgentRequest(context: context)
            case .heartbeat:
                return processHeartbeatRequest(context: context)
            case .houseArrest:
                return processHouseArrestRequest(context: context)
            case .listen, .closed:
                return false
            }
        }

        /// Handles one complete usbmux request and any resulting state change.
        private func processUSBMuxRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard let request = readUSBMuxRequest() else {
                return false
            }

            switch request.dictionary["MessageType"] as? String {
            case "ListDevices":
                let deviceList: [[String: Any]] = daemon.devices.map {
                    device in
                    var properties = device.properties
                    properties["SerialNumber"] = device.serialNumber
                    return [
                        "DeviceID": device.deviceID,
                        "Properties": properties,
                    ]
                }
                sendUSBMuxResponse(
                    ["DeviceList": deviceList],
                    tag: request.packet.tag,
                    context: context
                )
            case "Listen":
                daemon.recordListenConnectionOpen()
                sendUSBMuxResponse(
                    daemon.listenResponse,
                    tag: request.packet.tag,
                    context: context
                )
                for event in daemon.deviceEvents {
                    sendUSBMuxEvent(event, context: context)
                }
                if daemon.keepListenOpenAfterEvents {
                    state = .listen
                } else {
                    close(context: context)
                }
            case "ReadPairRecord":
                daemon.recordPairRecordRequest("ReadPairRecord")
                guard let pairingRecordData = daemon.pairingRecordData
                else {
                    sendUSBMuxResponse(
                        ["Number": 2],
                        tag: request.packet.tag,
                        context: context
                    )
                    return true
                }
                var response: [String: Any] = [
                    "PairRecordData": pairingRecordData
                ]
                if let pairingRecordStatus = daemon.pairingRecordStatus {
                    response["Number"] = pairingRecordStatus
                }
                sendUSBMuxResponse(
                    response,
                    tag: request.packet.tag,
                    context: context
                )
            case "ReadBUID":
                sendUSBMuxResponse(
                    ["BUID": daemon.systemBUID],
                    tag: request.packet.tag,
                    context: context
                )
            case "SavePairRecord":
                if
                    let identifier =
                        request.dictionary["PairRecordID"] as? String,
                    let data =
                        request.dictionary["PairRecordData"] as? Data
                {
                    daemon.recordSavedPairingRecord(
                        identifier: identifier,
                        data: data,
                        deviceID:
                            request.dictionary.uint32("DeviceID")
                    )
                }
                sendUSBMuxResponse(
                    ["Number": daemon.nextSavePairingRecordStatus()],
                    tag: request.packet.tag,
                    context: context
                )
            case "DeletePairRecord":
                if
                    let identifier =
                        request.dictionary["PairRecordID"] as? String
                {
                    daemon.recordRemovedPairingRecord(
                        identifier: identifier
                    )
                }
                sendUSBMuxResponse(
                    ["Number": daemon.removePairingRecordStatus],
                    tag: request.packet.tag,
                    context: context
                )
            case "Connect":
                let port = daemon.normalizedPort(
                    from: request.dictionary["PortNumber"]
                )
                daemon.recordConnectedPort(port)
                sendUSBMuxResponse(
                    ["Number": daemon.connectStatus],
                    tag: request.packet.tag,
                    context: context
                )
                guard daemon.connectStatus == 0 else {
                    return true
                }
                switch port {
                case 62_078:
                    state = .lockdown
                case 1_234:
                    state = .afc
                case 2_345:
                    state = .installationProxy
                case 3_456:
                    state = .misagent
                case 4_567:
                    state = .heartbeat
                    sendPlistMessage(
                        ["Interval": 2],
                        context: context
                    )
                case 5_678:
                    state = .houseArrest
                default:
                    close(context: context)
                }
            default:
                sendUSBMuxResponse(
                    ["Number": 1],
                    tag: request.packet.tag,
                    context: context
                )
            }
            return true
        }

        /// Handles one Lockdown request using the configured pairing fixtures.
        private func processLockdownRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard let request = readPlistMessage() else {
                return false
            }
            switch request["Request"] as? String {
            case "StartSession":
                sendPlistMessage(
                    [
                        "Result": "Success",
                        "SessionID": "fake-session",
                        "EnableSessionSSL": daemon.secureLockdown,
                    ],
                    context: context
                )
            case "GetValue":
                let value: Any
                switch request["Key"] as? String {
                case "UniqueDeviceID":
                    value = "fake-device-1"
                case "DevicePublicKey":
                    value = daemon.devicePublicKey
                case "WiFiAddress":
                    value = daemon.wiFiMACAddress
                default:
                    value = [
                        "UniqueDeviceID": "fake-device-1",
                        "DeviceName": "Fake Phone",
                        "ProductType": "iPhone16,2",
                        "ProductVersion": "18.0",
                        "BuildVersion": "22A000",
                    ]
                }
                sendPlistMessage(
                    [
                        "Result": "Success",
                        "Value": value,
                    ],
                    context: context
                )
            case "Pair":
                sendPlistMessage(
                    daemon.nextPairingResponse(),
                    context: context
                )
            case "Unpair":
                if
                    let pairRecord =
                        request["PairRecord"] as? [String: Any],
                    let hostIdentifier =
                        pairRecord["HostID"] as? String
                {
                    daemon.recordUnpairedHostIdentifier(
                        hostIdentifier
                    )
                }
                sendPlistMessage(
                    daemon.unpairingResponse,
                    context: context
                )
            case "StartService":
                let service = request["Service"] as? String ?? ""
                if request["EscrowBag"] is Data {
                    daemon.recordServiceStartedWithEscrow(service)
                }
                let port: Int
                switch service {
                case LockdownServiceName.afc.rawValue:
                    port = 1_234
                case LockdownServiceName.installationProxy.rawValue:
                    port = 2_345
                case LockdownServiceName.misagent.rawValue:
                    port = 3_456
                case LockdownServiceName.heartbeat.rawValue:
                    port = 4_567
                case LockdownServiceName.houseArrest.rawValue:
                    port = 5_678
                default:
                    sendPlistMessage(
                        [
                            "Result": "Failure",
                            "Error": "UnknownService",
                        ],
                        context: context
                    )
                    return true
                }
                sendPlistMessage(
                    [
                        "Result": "Success",
                        "Port": port,
                        "EnableServiceSSL":
                            daemon.secureServices.contains(service),
                    ],
                    context: context
                )
            default:
                sendPlistMessage(
                    [
                        "Result": "Failure",
                        "Error": "UnhandledRequest",
                    ],
                    context: context
                )
            }
            return true
        }

        /// Records one AFC operation and returns its canned response.
        private func processAFCRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard let packet = readAFCPacket() else {
                return false
            }
            daemon.recordAFCOperation(packet.operation)
            switch packet.operation {
            case 13:
                send(
                    fakeAFCFileOpenResponse(
                        packetNumber: packet.packetNumber,
                        handle: 99
                    ),
                    context: context
                )
            case 20:
                send(
                    fakeAFCStatusResponse(
                        packetNumber: packet.packetNumber,
                        status: 0
                    ),
                    context: context
                )
                close(context: context)
            default:
                send(
                    fakeAFCStatusResponse(
                        packetNumber: packet.packetNumber,
                        status: 0
                    ),
                    context: context
                )
            }
            return true
        }

        /// Records one InstallationProxy request and returns its canned response.
        private func processInstallationProxyRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard let request = readPlistMessage() else {
                return false
            }
            if let packagePath = request["PackagePath"] as? String {
                daemon.recordInstalledPackage(packagePath)
            }
            sendPlistMessage(
                ["Status": "Installing", "PercentComplete": 50],
                context: context
            )
            sendPlistMessage(
                ["Status": "Complete"],
                context: context
            )
            close(context: context)
            return true
        }

        /// Records one MISAgent request and returns its canned response.
        private func processMISAgentRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard let request = readPlistMessage() else {
                return false
            }
            let messageType =
                request["MessageType"] as? String ?? ""
            daemon.recordMISAgentMessageType(messageType)
            if messageType == "CopyAll" || messageType == "Copy" {
                sendPlistMessage(
                    [
                        "Status": 0,
                        "Payload": [Data([9, 9, 9])],
                    ],
                    context: context
                )
            } else {
                sendPlistMessage(
                    ["Status": 0],
                    context: context
                )
            }
            close(context: context)
            return true
        }

        /// Records one heartbeat command and closes the accepted channel.
        private func processHeartbeatRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard
                let request = readPlistMessage(),
                let command = request["Command"] as? String
            else {
                return false
            }
            daemon.recordHeartbeatReply(command)
            close(context: context)
            return true
        }

        /// Records one HouseArrest request and returns its canned response.
        private func processHouseArrestRequest(
            context: ChannelHandlerContext
        ) -> Bool {
            guard
                let request = readPlistMessage(),
                let command = request["Command"] as? String,
                let identifier = request["Identifier"] as? String
            else {
                return false
            }
            daemon.recordHouseArrestRequest(
                command: command,
                identifier: identifier
            )
            sendPlistMessage(
                ["Status": "Complete"],
                context: context
            )
            state = .afc
            return true
        }

        /// Parses one usbmux packet, or returns nil for incomplete or invalid input.
        private func readUSBMuxRequest() -> (
            packet: USBMuxPacket,
            dictionary: [String: Any]
        )? {
            guard
                inbound.readableBytes >= USBMuxPacket.headerLength,
                let rawLength = inbound.getInteger(
                    at: inbound.readerIndex,
                    endianness: .little,
                    as: UInt32.self
                ),
                let length = Int(exactly: rawLength),
                length >= USBMuxPacket.headerLength,
                inbound.readableBytes >= length,
                let headerBytes = inbound.readBytes(
                    length: USBMuxPacket.headerLength
                ),
                let payloadBytes = inbound.readBytes(
                    length: length - USBMuxPacket.headerLength
                ),
                let packet = try? USBMuxPacket.decode(
                    header: Data(headerBytes),
                    payload: Data(payloadBytes)
                ),
                let dictionary = try? PropertyListCodec.decode(
                    packet.payload
                ) as? [String: Any]
            else {
                return nil
            }
            return (packet, dictionary)
        }

        /// Parses one length-prefixed property-list frame.
        private func readPlistMessage() -> [String: Any]? {
            guard
                inbound.readableBytes >= 4,
                let rawLength = inbound.getInteger(
                    at: inbound.readerIndex,
                    endianness: .big,
                    as: UInt32.self
                ),
                let length = Int(exactly: rawLength),
                inbound.readableBytes >= length + 4
            else {
                return nil
            }
            inbound.moveReaderIndex(forwardBy: 4)
            guard
                let payload = inbound.readBytes(length: length)
            else {
                return nil
            }
            return try? PropertyListCodec.decode(
                Data(payload)
            ) as? [String: Any]
        }

        /// Parses one AFC packet, or returns nil for incomplete or invalid input.
        private func readAFCPacket() -> FakeAFCPacket? {
            let start = inbound.readerIndex
            guard
                inbound.readableBytes >= 40,
                inbound.getBytes(at: start, length: 8) ==
                    Array("CFA6LPAA".utf8),
                let entireLength = inbound.getInteger(
                    at: start + 8,
                    endianness: .little,
                    as: UInt64.self
                ),
                entireLength >= 40,
                let length = Int(exactly: entireLength),
                inbound.readableBytes >= length,
                let packetNumber = inbound.getInteger(
                    at: start + 24,
                    endianness: .little,
                    as: UInt64.self
                ),
                let operation = inbound.getInteger(
                    at: start + 32,
                    endianness: .little,
                    as: UInt64.self
                )
            else {
                return nil
            }
            inbound.moveReaderIndex(forwardBy: length)
            return FakeAFCPacket(
                operation: operation,
                packetNumber: packetNumber
            )
        }

        /// Encodes and flushes one tagged usbmux response.
        private func sendUSBMuxResponse(
            _ dictionary: [String: Any],
            tag: UInt32,
            context: ChannelHandlerContext
        ) {
            guard
                let payload = try? PropertyListCodec.encode(dictionary),
                let packet = try? USBMuxPacket(
                    tag: tag,
                    payload: payload
                ).encoded()
            else {
                return
            }
            send(packet, context: context)
        }

        /// Encodes and flushes one usbmux attachment event.
        private func sendUSBMuxEvent(
            _ event: USBMuxDeviceEvent,
            context: ChannelHandlerContext
        ) {
            let dictionary: [String: Any]
            switch event {
            case .attached(let device):
                dictionary = [
                    "MessageType": "Attached",
                    "DeviceID": device.deviceID,
                    "Properties": [
                        "SerialNumber": device.serialNumber,
                        "ConnectionType":
                            device.properties["ConnectionType"] ??
                            "USB",
                    ],
                ]
            case .detached(let deviceID, let serialNumber):
                var detached: [String: Any] = [
                    "MessageType": "Detached",
                    "DeviceID": deviceID,
                ]
                if let serialNumber {
                    detached["SerialNumber"] = serialNumber
                }
                dictionary = detached
            }
            sendUSBMuxResponse(
                dictionary,
                tag: 0,
                context: context
            )
        }

        /// Encodes and flushes one length-prefixed property-list frame.
        private func sendPlistMessage(
            _ dictionary: [String: Any],
            context: ChannelHandlerContext
        ) {
            guard
                let message = try? PropertyListMessageFramer.encode(
                    dictionary
                )
            else {
                return
            }
            send(message, context: context)
        }

        /// Writes raw bytes through the channel's outbound buffer.
        private func send(
            _ data: Data,
            context: ChannelHandlerContext
        ) {
            var buffer = context.channel.allocator.buffer(
                capacity: data.count
            )
            buffer.writeBytes(data)
            context.writeAndFlush(
                wrapOutboundOut(buffer),
                promise: nil
            )
        }

        /// Marks the state closed before closing the accepted channel.
        private func close(context: ChannelHandlerContext) {
            state = .closed
            context.close(promise: nil)
        }
    }

    /// Converts a usbmux network-order port value to host order.
    private func normalizedPort(from value: Any?) -> UInt16 {
        let raw = (value as? NSNumber)?.uint32Value ?? value as? UInt32 ?? 0
        return UInt16(truncatingIfNeeded: raw).bigEndian
    }

    /// Appends one requested service port to the assertion record.
    private func recordConnectedPort(_ port: UInt16) {
        lock.lock()
        _connectedPorts.append(port)
        lock.unlock()
    }

    /// Appends one AFC operation code to the assertion record.
    private func recordAFCOperation(_ operation: UInt64) {
        lock.lock()
        _afcOperations.append(operation)
        lock.unlock()
    }

    /// Appends one InstallationProxy package path to the assertion record.
    private func recordInstalledPackage(_ packagePath: String) {
        lock.lock()
        _installedPackagePaths.append(packagePath)
        lock.unlock()
    }

    /// Appends one MISAgent message type to the assertion record.
    private func recordMISAgentMessageType(_ messageType: String) {
        lock.lock()
        _misagentMessageTypes.append(messageType)
        lock.unlock()
    }

    /// Appends one escrow-authorized service to the assertion record.
    private func recordServiceStartedWithEscrow(_ service: String) {
        lock.lock()
        _servicesStartedWithEscrow.append(service)
        lock.unlock()
    }

    /// Appends one heartbeat command to the assertion record.
    private func recordHeartbeatReply(_ command: String) {
        lock.lock()
        _heartbeatReplies.append(command)
        lock.unlock()
    }

    /// Appends one HouseArrest request to the assertion record.
    private func recordHouseArrestRequest(command: String, identifier: String) {
        lock.lock()
        _houseArrestRequests.append([
            "Command": command,
            "Identifier": identifier,
        ])
        lock.unlock()
    }

    /// Replaces the recorded pairing payload and its usbmux attachment.
    private func recordSavedPairingRecord(
        identifier: String,
        data: Data,
        deviceID: UInt32?
    ) {
        lock.lock()
        _savedPairingRecordIdentifier = identifier
        _savedPairingRecordData = data
        _savedPairingRecordDeviceID = deviceID
        lock.unlock()
    }

    /// Records the host pairing-record key requested for deletion.
    private func recordRemovedPairingRecord(identifier: String) {
        lock.lock()
        _removedPairingRecordIdentifier = identifier
        _pairRecordRequests.append("DeletePairRecord")
        lock.unlock()
    }

    /// Records one pair-record request type.
    private func recordPairRecordRequest(_ messageType: String) {
        lock.withLock {
            _pairRecordRequests.append(messageType)
        }
    }

    /// Returns the result for the next save and logs the request.
    private func nextSavePairingRecordStatus() -> Int {
        lock.withLock {
            _pairRecordRequests.append("SavePairRecord")
            guard !savePairingRecordStatuses.isEmpty else {
                return savePairingRecordStatus
            }
            return savePairingRecordStatuses.removeFirst()
        }
    }

    /// Records the host identity carried by a Lockdown Unpair request.
    private func recordUnpairedHostIdentifier(_ identifier: String) {
        lock.lock()
        _unpairedHostIdentifier = identifier
        lock.unlock()
    }

    /// Returns the next configured pairing response and counts the attempt.
    private func nextPairingResponse() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        _pairingAttemptCount += 1
        guard !pairingResponses.isEmpty else {
            return [
                "Request": "Pair",
                "Error": "PairingDialogResponsePending",
            ]
        }
        return pairingResponses.removeFirst()
    }
}

/// Parsed AFC request metadata used by the fake service handler.
private struct FakeAFCPacket {
    /// AFC operation code from the packet header.
    let operation: UInt64

    /// AFC packet number echoed by the response.
    let packetNumber: UInt64
}

/// Encodes an AFC status response.
private func fakeAFCStatusResponse(packetNumber: UInt64, status: UInt64) -> Data {
    var payload = Data()
    payload.appendLittleEndian(status)
    return fakeAFCResponse(packetNumber: packetNumber, operation: 1, payload: payload)
}

/// Encodes an AFC file-open response.
private func fakeAFCFileOpenResponse(packetNumber: UInt64, handle: UInt64) -> Data {
    var payload = Data()
    payload.appendLittleEndian(handle)
    return fakeAFCResponse(packetNumber: packetNumber, operation: 14, payload: payload)
}

/// Encodes one AFC response packet with the supplied operation and payload.
private func fakeAFCResponse(packetNumber: UInt64, operation: UInt64, payload: Data) -> Data {
    var data = Data("CFA6LPAA".utf8)
    data.appendLittleEndian(UInt64(40 + payload.count))
    data.appendLittleEndian(UInt64(40 + payload.count))
    data.appendLittleEndian(packetNumber)
    data.appendLittleEndian(operation)
    data.append(payload)
    return data
}
