# rork-device

[![Swift](https://img.shields.io/badge/Swift-6.1-orange.svg)](Package.swift)
[![SwiftPM](https://img.shields.io/badge/SwiftPM-supported-brightgreen.svg)](Package.swift)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

Modern Swift tools and libraries for iOS device communication.

`rork-device` is an open-source Swift package for developer workflows that
need to communicate with physical iOS devices. It provides a library-first API
and a matching `rorkdevice` CLI.

The project is intentionally built as independent Swift code with protocol-level
tests and clear public API boundaries.

## Features

- **Swift-first library** - the `RorkDevice` module exposes device discovery,
  Lockdown sessions, service startup, and app-management APIs directly to Swift
  applications.
- **Opt-in browser transport** - Swift 6.3 clients can add `RorkDeviceWeb` to
  pair an Apple device, open Lockdown sessions, browse installed apps, transfer
  files, and install IPAs through a browser-provided WebUSB connection.
- **Command-line tools** - the `rorkdevice` CLI supports device inspection,
  file access, app listing, provisioning-profile management, IPA installation,
  app removal, and CoreDevice process launch and termination.
- **Host pairing lifecycle** - generate the certificate material required by
  Lockdown, drive the iPhone Trust flow, save accepted records through
  `usbmuxd` with an optional host copy, export complete property lists,
  validate existing trust, and remove trust from both the device and host.
- **Developer Mode diagnostics** - read the current AMFI status or reveal the
  Developer Mode setting without enabling it or restarting the device
  automatically.
- **Remote identity lifecycle** - generate, validate, and atomically persist
  complete CoreDevice identities with owner-only file permissions.
- **Remote trust enrollment** - distinguish typed device rejections and
  complete manual trust for newly generated or existing identities.
- **CoreDevice userspace networking** - negotiate the Lockdown packet tunnel,
  run an embedded IPv6/TCP backend, and expose device services through the
  destination-prefixed loopback protocol used by existing device tools.
- **SwiftNIO transports** - connect through local `usbmuxd` or a known direct
  Lockdown endpoint with non-blocking TCP and Unix-domain socket streams.
- **Remote-pairing tunnels** - authenticate an existing remote-pairing identity,
  establish a TLS 1.2 PSK-protected CDTunnel, and exchange complete IPv6
  packets through the negotiated link.
- **Remote services** - connect to Remote Service Discovery through an active
  tunnel, complete its HTTP/2 and RemoteXPC handshake, and use the advertised
  services through the same high-level `DeviceSession` APIs or any
  `DeviceTransport` that reaches the tunnel's private service ports.
- **Tunnel diagnostics** - inspect the negotiated network configuration and
  TLS cipher suite without coupling application behavior to transport-specific
  metadata.
- **Device events** - watch usbmux attach and detach events through an
  `AsyncThrowingStream`.
- **Secure sessions** - upgrade Lockdown and secure service connections through
  a public `SecureSessionUpgrader` protocol, with a SwiftNIO SSL backend enabled
  by default for the package's built-in transports.
- **Lockdown values** - query common device identity and OS metadata through a
  typed `DeviceInfo` summary or emit the complete scalar dictionary as
  machine-readable CLI JSON.
- **Paired companion devices** - list devices paired through an iPhone and read
  their registry names and model numbers.
- **AFC staging** - create `/PublicStaging` and upload IPA files or in-memory
  IPA bytes before installation.
- **AFC file access** - list directories, read file metadata, download files,
  upload files, remove paths, and move paths.
- **HouseArrest containers** - vend app Documents or full app containers as AFC
  clients when the device permits access.
- **Provisioning profiles** - install, remove, and copy CMS-wrapped
  `.mobileprovision` payloads through MISAgent.
- **Application management** - browse installed apps, install staged IPA
  packages, uninstall through InstallationProxy, and launch or terminate apps
  through CoreDevice's direct RemoteXPC app service.
- **Structured progress** - expose InstallationProxy progress events and typed
  protocol errors for application workflows.
- **Protocol test harness** - validate usbmux, Lockdown, remote pairing,
  RemoteXPC, Remote Service Discovery, AFC, MISAgent, and InstallationProxy
  behavior with fake service peers and protocol fixtures.
- **Physical-device smoke tests** - provide an opt-in release check for list,
  info, provisioning-profile install/copy, IPA install, and IPA uninstall.

See [Docs/Roadmap.md](Docs/Roadmap.md) for release scope, current limitations,
and planned services such as Wi-Fi discovery, syslog, crash reports,
debugserver, developer image mounting, backup, and restore.

## Installation

Add `rork-device` to the package dependencies:

```swift
dependencies: [
    .package(url: "https://github.com/rorkai/rork-device.git", from: "0.9.40"),
]
```

Then add the library product to the target that communicates with devices:

```swift
.target(
    name: "DeviceIntegration",
    dependencies: [
        .product(name: "RorkDevice", package: "rork-device"),
    ]
)
```

`RorkDevice` remains available when the package manifest is evaluated by Swift
6.0 or newer. The optional `RorkDeviceWeb` product requires a Swift 6.3 or newer
toolchain and can be added independently:

```swift
.target(
    name: "BrowserDeviceIntegration",
    dependencies: [
        .product(name: "RorkDeviceWeb", package: "rork-device"),
    ]
)
```

## Lockdown Example

`discoverDevices()` preserves every route reported by usbmux, including
separate USB and network records for the same physical device. When the UDID is
already known, use `discoverDevice(identifier:)` to prefer USB while retaining
network fallback.

```swift
import Foundation
import RorkDevice

let client = DeviceClient()
let devices = try await client.discoverDevices()
let pairing = try PairingRecord.load(from: URL(fileURLWithPath: "pairing.plist"))

guard let device = devices.first else {
    throw RorkDeviceError.invalidInput("No device found.")
}

let session = try await client.connect(to: device, using: pairing)
let info = try await session.fetchDeviceInfo()
print(info.deviceName ?? "Unnamed device")

try await session.installApplication(
    at: URL(fileURLWithPath: "App.ipa"),
    bundleIdentifier: "com.example.app"
) { progress in
    print(progress.status, progress.percentComplete ?? -1)
}
```

Low-level `LockdownClient` callers can use typed keys for individual values
while retaining `value(domain:key:)` for whole domains and unusual payloads:

```swift
let name = try await lockdown.value(for: .deviceName)
let customKey = LockdownValueKey<Int>(
    "CustomCount",
    domain: "com.example.values"
)
let count = try await lockdown.value(for: customKey)
```

### Host Copy of Pairing Records

`usbmuxd` stores pairing records for every tool on the host, but the Windows
Apple Mobile Device Service is less reliable at it (2026-12-09). It answers
`SavePairRecord` with 183 (`ERROR_ALREADY_EXISTS`) instead of replacing a
stored record, and on some Windows 11 builds it answers `SavePairRecord` or a
`ReadPairRecord` right after a successful save with 22.

`USBMuxClient.savePairingRecord` handles the first case by deleting the stored
record and saving again. For the second, give `DeviceClient` a
`PairingRecordStore`. Pairing then keeps the accepted record in the store
before saving it through usbmux. If usbmux refuses the record after the store
saved it, pairing still succeeds and reports
`.usbmuxRefusedPairingRecord(code:)`. If the store could not save it, the
usbmux error is thrown, as it is without a store. `pairingRecord(for:)`
returns the stored copy without asking usbmux, because it is the record this
client paired last, while usbmux may still hold an older one it refused to
replace. usbmux supplies records only for devices the client has not paired,
such as ones trusted through Finder. If the device later stops trusting the
stored copy, pairing again replaces it.

```swift
let client = DeviceClient(pairingRecordStore: PairingRecordStore())
```

The `rorkdevice` CLI always uses a store in
`PairingRecordStore.defaultDirectory`, which is
`rork-device/PairingRecords` under the user's application support directory.
Each record is a property list named after the device UDID and readable only
by the current user, because it holds the host private keys. A failed save
removes the device's earlier copy. If the directory refuses deletes as well,
that copy keeps winning over usbmux, so restore write access to the directory
and delete the device's file before pairing again.

## Paired Companion Devices

`DeviceSession` returns common companion identity fields as a snapshot:

```swift
let companions = try await session.pairedCompanionDevices()
for companion in companions {
    print(companion.udid, companion.name ?? "Unnamed companion")
}
```

Typed registry keys keep the set of wire names open while declaring each
response type. `companionValue(for:on:)` handles the per-request service
lifecycle required by affected iOS versions:

```swift
let companions = try await session.pairedCompanionDevices()
if let identifier = companions.first?.udid {
    let displayName = try await session.companionValue(
        String.self,
        forKey: "VendorDisplayName",
        on: identifier
    )
    print(displayName ?? "No custom display name")
}
```

## WebUSB

`RorkDeviceWeb` owns the Swift/WASM side of direct Apple USB communication. It
selects and claims the compatible WebUSB interface, negotiates direct usbmux,
and adapts its virtual service streams to the existing Lockdown, AFC, and
InstallationProxy APIs. JavaScript objects and packet framing remain internal.

Requesting a device must run from a browser user activation, such as a button
click:

```swift
import RorkDevice
import RorkDeviceWeb

guard WebUSB.isSupported else {
    throw WebUSBError.unavailable
}

let device = try await WebUSB.requestDevice()
let connection = try await device.connect()

let hostIdentifier = WebUSBHostIdentifier()
let pairingRecord = try await connection.pair(
    using: hostIdentifier
) { progress in
    if progress == .waitingForUserConfirmation {
        print("Approve the Trust dialog on the iPhone.")
    }
}

let session = try await connection.openSession(
    using: pairingRecord
)
let applications = try await session.installedApplications()
print("Installed applications:", applications.count)

await connection.close()
```

Persist `hostIdentifier` once for the browser application installation and
persist each accepted `pairingRecord` for its device. On later visits, decode
the same `WebUSBHostIdentifier` and call `openSession(using:)` with the saved
record instead of pairing again.

WebUSB and native device services cannot own the iPhone's direct USB interface
at the same time. An object returned by `authorizedDevices()` can also remain
invalid after another application temporarily owns that interface. Use
`authorizedDevices()` only for passive discovery or an automatic first
attempt. An explicit Connect or Retry action should invoke `requestDevice()`
directly from its click handler so the browser supplies a current handle.
Browsers require the permission picker to consume that user activation.

Always call `WebUSBDeviceConnection.close()` when leaving the device workflow.
The connection releases and resets the interface so the host operating system
and native usbmux clients can discover the iPhone again.

The embedding web application remains responsible for user activation,
permission UI, storage, progress presentation, and reconnect policy.

## CoreDevice Userspace Tunnel

The complete local-device route can be built without an external tunnel
process. `DeviceClient` reads the trusted Lockdown record from `usbmuxd`,
`RemotePairingIdentity` owns the stable CoreDevice credential, and the
userspace network exposes device TCP services without creating a privileged
system interface:

```swift
import Foundation
import RorkDevice

let client = DeviceClient()
let devices = try await client.discoverDevices()
guard let device = devices.first else {
    throw RorkDeviceError.invalidInput("No device found.")
}

let pairingRecord = try await client.pairingRecord(
    for: device.identifier
)
let session = try await client.connect(
    to: device,
    using: pairingRecord
)
let identity = try RemotePairingIdentity.loadOrCreate(
    at: URL(fileURLWithPath: "remote-pairing.plist")
)
let packetTunnel = try await session.openCoreDeviceTunnel()
let network = try CoreDeviceUserspaceNetwork(tunnel: packetTunnel)
let gateway = try await CoreDeviceUserspaceGateway.start(network: network)
defer {
    gateway.close()
}

try await RemotePairingTrust.establishIfNeeded(
    for: identity,
    using: network,
    discoveryPort: network.configuration.serviceDiscoveryPort
)

let remoteSession = try await client.connect(
    toRemoteServicesUsing: network,
    discoveryPort: network.configuration.serviceDiscoveryPort
)
try await remoteSession.launchApplication(
    bundleIdentifier: "com.example.app",
    options: ApplicationLaunchOptions(
        arguments: ["--diagnostic"],
        environment: ["EXAMPLE_MODE": "test"],
        terminateExistingProcess: true
    )
)

print("Device:", network.configuration.deviceAddress)
print("RSD port:", network.configuration.serviceDiscoveryPort)
print("Gateway:", "\(gateway.host):\(gateway.port)")
```

`loadOrCreate(at:)` writes a binary property list with mode `0600` and returns
the same identity on later launches. The first trust attempt may require the
user to approve the identity on the iPhone; later attempts verify the stored
identity without repeating enrollment.

`CoreDeviceUserspaceGateway` accepts the 20-byte destination preamble used by
userspace-aware device tools: the device's 16-byte IPv6 address followed by a
little-endian 32-bit service port. Keep the listener on loopback unless the
application adds its own access control.

The CLI owns the same lifecycle and prints a newline-delimited JSON endpoint
after the tunnel and trust checks are ready:

```bash
rorkdevice tunnel start \
  --udid 00008140-000000000000001C \
  --identity remote-pairing.plist
```

With `--reconnect`, tunnel loss no longer ends the process. The command
re-establishes the tunnel with exponential backoff (1s doubling to a 60s
ceiling, restarting after every healthy tunnel), retries immediately when the
device reattaches over usbmux, and reports each transition as a
newline-delimited JSON event on stdout. Failures that prompt nothing on the
device, such as a locked phone answering the tunnel service with
PasswordProtected, retry at most ten seconds apart, so an unlock is picked
up within seconds while prompt-driving failures keep the full ceiling:

| Event               | Meaning                                                                                        |
| ------------------- | ---------------------------------------------------------------------------------------------- |
| `ready`             | The tunnel accepts local clients. Repeated after every re-establishment with fresh parameters. |
| `waiting-for-trust` | Enrollment is waiting for the device's Trust approval; supervisors should extend their timeout. |
| `tunnel-lost`       | A ready tunnel died. `reason` carries the terminal error and `failure` its classification.     |
| `re-establishing`   | The next attempt is scheduled. Carries `attempt`, `delayMs`, the latest `reason`, and `failure`. |

Re-established tunnels reuse the previous local gateway port when it is still
available, and always publish new device address and RSD port values, so
consumers must adopt each `ready` event's parameters. The process still exits
on startup conditions that cannot heal, such as an unreadable identity file or
invalid flags.

`tunnel start` requests a 4,000-byte tunnel MTU by default and adopts
whatever the device grants. Together with RFC 7323 window scaling and
one-megabyte TCP windows, this cuts large-transfer wall time by roughly 45%
compared to the previous 1,280-byte configuration. Do not request more:
devices grant values above 8,000 and then silently drop the resulting frames.
`--mtu` accepts any value down to the IPv6 minimum of 1,280 and serves as the
rollback lever.

With `--serve` (requires `--reconnect`), the process also accepts operation
requests as newline-delimited JSON on standard input and replies on standard
output. Each request carries a caller-chosen `id` that every reply repeats:

```text
-> {"id":"1","op":"ping"}
<- {"id":"1","event":"op-result","ok":true}
-> {"id":"2","op":"capabilities"}
<- {"id":"2","event":"op-result","ok":true,"capabilities":["ping","capabilities","apps-list","run"]}
-> {"id":"3","op":"apps-list","type":"all"}
<- {"id":"3","event":"op-result","ok":true,"apps":[{"bundleIdentifier":"com.example.app", ...}]}
-> {"id":"4","op":"run","argv":["apps","list","--type=all","--json"]}
<- {"id":"4","event":"op-result","ok":true,"output":"[{\"bundleIdentifier\":\"com.example.app\", ...}]\n"}
```

Device-backed operations run through one shared Remote Service Discovery
session that the agent opens over its own tunnel when a cycle becomes ready,
so they skip the process spawn and the discovery handshake that running the
equivalent CLI command per operation costs. A request that arrives while the
tunnel is down waits up to thirty seconds for the next ready and then fails
with the last reported failure reason.

`run` executes an ordinary CLI command in-process and replies with the
command's standard output in an `output` field, so anything a supervisor
parses from the shell today parses identically from the pipe. It serves the
`apps`, `files`, `info`, `install`, `launch`, `profiles`, `terminate`, and
`uninstall` families. Tunnel, pairing, image, and discovery commands are
rejected, since they need a route the serving agent does not hold.
Connection flags are rejected rather than ignored. A served command reuses
the agent's session without reading them, so accepting them would let a
request that names another device run against the served device and exit
cleanly. `apps-list` remains as a structured alternative that
accepts the same `type` values as `apps list` and answers with the same
entry fields as its `--json` output.

A failed operation answers with `"ok":false`, the human-readable `error`, and
its machine-readable `failure` (see [Machine-Readable Failures](#machine-readable-failures)):

```text
<- {"id":"5","event":"op-result","ok":false,"error":"RemoteXPC reset HTTP/2 stream 3 with error code 5.","failure":{"code":"stream-reset","message":"RemoteXPC reset HTTP/2 stream 3 with error code 5.","details":{"streamIdentifier":3,"http2ErrorCode":5}}}
```

Unknown operations answer with `"ok":false` and malformed lines answer with an
`op-error` event. Neither ends the process. The `ready` event lists the
accepted operations in a `capabilities` field so supervisors know what they
can route through the pipe. In serving mode, end-of-file on standard input
still stops the process, so the parent-death contract below holds without the
separate flag.

Supervisors that spawn the tunnel as a child process should also pass
`--exit-when-stdin-closes` and keep a pipe attached to the agent's standard
input. When the supervisor dies — cleanly or by crashing — the pipe reaches
end-of-file and the agent stops itself (winding down in an orderly way, with a
bounded five-second fallback), so a reconnecting agent can never outlive the
process responsible for it.

### Machine-Readable Failures

Supervisors classify failures by a stable `code` instead of matching the
English error text. A failure is a JSON object:

```json
{
  "code": "tunnel-unavailable",
  "message": "Transport error: The tunnel is not ready (last failure: Lockdown error: StartService failed: PasswordProtected) and no session became available in time.",
  "cause": {
    "code": "device-locked",
    "message": "Lockdown error: StartService failed: PasswordProtected"
  }
}
```

`code` and `message` are always present. `message` is the same text the CLI
prints. `details` appears when the error carries typed context, such as
`deviceIdentifier`, `streamIdentifier` and `http2ErrorCode` for a reset
RemoteXPC stream, `status`, `deviceErrorCode`, `rejectionCode`,
`retryAfterMilliseconds`, `port`, `serviceName`, or `installationResultCode`.
`cause` appears when the failure reports an earlier one, such as the tunnel
loss behind a request that ran out of patience. Codes keep their meaning
across releases and new codes may be added, so treat an unrecognized code like
`unknown`. The codes are listed in `RorkDeviceFailure.Code`. These are the
ones supervisors usually act on:

| Code                            | Meaning                                                                       |
| ------------------------------- | ----------------------------------------------------------------------------- |
| `device-not-found`              | No attached device matched the requested selection.                           |
| `device-disconnected`           | usbmux reported the device gone when opening a connection. See below.         |
| `device-locked`                 | The device must be unlocked first.                                            |
| `connection-closed`             | The peer closed or reset the connection, or a torn-down tunnel closed it.     |
| `stream-reset`                  | The device reset a RemoteXPC HTTP/2 stream.                                   |
| `timeout`                       | An operation inside `rorkdevice` exceeded its deadline.                       |
| `tunnel-unavailable`            | A served request outlived the tunnel's absence. `cause` says why it was down. |
| `trust-not-recognized`          | The device does not recognize the remote-pairing identity.                    |
| `pairing-approval-incomplete`   | The user declined the Trust prompt or did not finish the passcode approval.   |
| `service-not-advertised`        | The device does not list `details.serviceName`. See below.                    |
| `app-limit-reached`             | The device already holds the most apps free developer profiles allow.         |
| `provisioning-profile-rejected` | No valid provisioning profile authorizes the app on this device.              |
| `os-version-too-low`            | The app requires a newer OS than the device runs.                             |
| `installation-failed`           | Any other InstallationProxy error. See below.                                 |
| `invalid-input`                 | The command line or a request was invalid.                                    |
| `unknown`                       | No more specific classification.                                              |

After `device-disconnected`, look the device up again before retrying. usbmux
gives a device a new device ID each time it attaches, so a `Device` found
before the detach cannot reach the device once it comes back. `rorkdevice`
looks the device up at the start of every command and every `--reconnect`
attempt.

A device that detaches while a connection is already open reports
`connection-closed`, because the closed socket does not say why it closed.
Treat `connection-closed` during a long transfer as a possible disconnect.

`service-not-advertised` with `serviceName` `com.apple.coredevice.appservice`
usually means the Developer Disk Image is not mounted yet. Mount it with
`rorkdevice image mount` or `rorkdevice image auto`. When the mount reports
`requiresTunnelRestart`, start a new tunnel before retrying, because Remote
Service Discovery captures its service list when the tunnel opens.

InstallationProxy failures carry the device's error identifier in
`details.deviceErrorCode` (such as `ApplicationVerificationFailed`) and its
MobileInstallation result code in `details.installationResultCode` as an
unsigned integer (`0xE8008015` is `3892346901`). The result code comes from
the response's `ErrorDetail`. When that is absent, it comes from the
standalone `0xE800xxxx` token the description repeats, and the description's
wording is never read. `app-limit-reached` means result `0xE8008021`,
`provisioning-profile-rejected` means result `0xE8008015`, and
`os-version-too-low` means error `DeviceOSVersionTooLow`. Other values stay
`installation-failed`, so match `deviceErrorCode` and `installationResultCode`
for them.

The failure appears in three places:

- `tunnel start --serve` replies to failed operations with a `failure` field.
- `tunnel start --reconnect` adds `failure` to `tunnel-lost` and
  `re-establishing` events.
- Any command run with `RORKDEVICE_FAILURE_FORMAT=json` in its environment
  ends a failed run (non-zero exit status) with one extra standard-error line,
  after the usual error text: `{"failure":{...}}`. Without the variable the
  output is unchanged.

```console
$ RORKDEVICE_FAILURE_FORMAT=json rorkdevice info --udid 00008150-TEST
Error: No matching device found.
{"failure":{"code":"device-not-found","details":{"deviceIdentifier":"00008150-TEST"},"message":"No matching device found."}}
```

Swift callers can classify any thrown error with `RorkDeviceFailure(error)`.
`RorkDeviceFailure` is `Codable`, and decoding a code from a newer release
yields `.unknown`.

## Direct Remote-Pairing Tunnel

For applications that already have a direct remote-pairing control endpoint,
`RemotePairingTunnel` verifies an accepted identity, negotiates an encrypted
private IPv6 link, and returns the network parameters needed by the
application's packet interface:

```swift
import Foundation
import RorkDevice

guard RemotePairingTunnel.isSupported else {
    throw RorkDeviceError.secureSessionUnsupported
}

let tunnel = try await RemotePairingTunnel.connect(
    to: "10.7.0.1",
    using: identity
)
defer { tunnel.close() }

let network = tunnel.configuration
print("Host address:", network.hostAddress)
print("Device address:", network.deviceAddress)
print("MTU:", network.maximumTransmissionUnit)

if let cipherSuite = tunnel.tlsCipherSuite {
    print("TLS cipher suite:", cipherSuite)
}
```

`RemotePairingTunnel` exchanges complete IPv6 packets through
`sendPacket(_:)` and `receivePacket()`. The application must configure a packet
interface from `configuration` and continuously bridge packets between that
interface and the tunnel. After the route to `deviceAddress` is active, connect
to the negotiated Remote Service Discovery endpoint:

```swift
let session = try await DeviceClient().connect(
    toRemoteServicesAt: network.deviceAddress,
    port: network.serviceDiscoveryPort
)
let applications = try await session.installedApplications()
```

The returned `DeviceSession` retains the discovery connection, but the
application must also retain `RemotePairingTunnel` for as long as it uses any
advertised service. Network Extension integrations on Apple platforms can use
`connect(to:port:using:through:requestedMaximumTransmissionUnit:timeout:)` to
bind the control and TLS connections to a specific `NWInterface`.

The direct remote-pairing path remains independent from the Lockdown
CoreDevice userspace network. Applications can choose the route appropriate to
their process and platform while reusing the same identity, trust, and
`DeviceSession` APIs.

## Platform Support

The native package supports macOS 13 or later, iOS 16 or later, and Windows 10
x64 or later. The manifest's `platforms` field declares Apple deployment
minimums. Swift Package Manager does not use that field to gate Windows hosts.

The primary Windows archive, `rorkdevice-windows-x64.zip`, contains one
`rorkdevice.exe` and the accompanying legal notices. The executable statically
incorporates its Swift libraries but continues to use the x64 Microsoft Visual
C++ runtime. Install the current Microsoft Visual C++ Redistributable if
`MSVCP140.dll` or `VCRUNTIME140.dll` is unavailable. The pinned Windows SDK
does not provide `/MT` runtime variants, so these dependencies cannot be
folded into the executable. Each release publishes `checksums.txt` beside its
ZIP archives so downloads can be verified before extraction.

```sh
shasum -a 256 -c checksums.txt
```

The native and browser targets resolve coordinated networking revisions across
every host because Swift Package Manager constructs one dependency graph. This
keeps Windows and WASI support available without changing APIs between
platforms.

The `RorkDeviceWeb` product targets WASI with JavaScriptKit and requires an
embedding JavaScript environment that exposes WebUSB and Web Crypto. Lockdown
secure-session upgrades use the package's TLS backend for native connections and
transport-neutral browser streams.

`RemotePairingTunnel.isSupported` reports whether the bundled remote-pairing
transport is available in the current process. Calling `connect` when it is not
available throws `RorkDeviceError.secureSessionUnsupported` before opening a
network connection.

Platform-specific remote-pairing transport selection is isolated behind an
internal boundary so a portable backend can be added later without changing
the high-level tunnel or `DeviceSession` APIs. The direct
`RemotePairingTunnel` TLS-PSK backend currently requires Apple networking and
security frameworks, so `isSupported` remains false on Windows and Linux.

## Usage

`rorkdevice` uses Swift ArgumentParser. Commands are grouped by the device
workflow they drive:

```bash
rorkdevice list
rorkdevice list --details --json
rorkdevice watch --json
rorkdevice pairing establish --udid DEVICE-UDID
rorkdevice pairing export --udid DEVICE-UDID --output pairing.plist
rorkdevice pairing remove --udid DEVICE-UDID
rorkdevice pairing validate --udid DEVICE-UDID
rorkdevice developer-mode status --udid DEVICE-UDID --json
rorkdevice image list --udid DEVICE-UDID
rorkdevice image list --udid DEVICE-UDID --json
rorkdevice image mount --udid DEVICE-UDID --path RestoreDirectory
rorkdevice image auto --udid DEVICE-UDID --archive-url https://example.com/DDI.zip --sha256 HEX
rorkdevice image unmount --udid DEVICE-UDID
rorkdevice companions list --udid DEVICE-UDID --json
rorkdevice info --pairing-record pairing.plist
rorkdevice files list / --pairing-record pairing.plist
rorkdevice files list / --pairing-record pairing.plist --json
rorkdevice files info /PublicStaging --pairing-record pairing.plist --json
rorkdevice files list / --bundle-identifier com.example.app --pairing-record pairing.plist
rorkdevice apps list --pairing-record pairing.plist
rorkdevice apps list --pairing-record pairing.plist --json
rorkdevice launch com.example.app --kill-existing \
  --userspace-device-address fd92:fbe0:acf3::2 \
  --userspace-gateway-port 60112 \
  --remote-service-discovery-port 54130
rorkdevice terminate com.example.app \
  --userspace-device-address fd92:fbe0:acf3::2 \
  --userspace-gateway-port 60112 \
  --remote-service-discovery-port 54130
rorkdevice profiles install Profile.mobileprovision --pairing-record pairing.plist
rorkdevice profiles copy --output-directory Profiles --pairing-record pairing.plist
rorkdevice profiles remove PROFILE-UUID --pairing-record pairing.plist
rorkdevice install App.ipa --bundle-identifier com.example.app --pairing-record pairing.plist
rorkdevice uninstall com.example.app --pairing-record pairing.plist
rorkdevice remote-pairing diagnose --udid DEVICE-UDID --identity selfIdentity.plist --json
rorkdevice remote-pairing trust --identity selfIdentity.plist --device-address fd01:172:3c68::1 --discovery-port 54130 --gateway-port 60106
rorkdevice tunnel start --udid DEVICE-UDID --identity selfIdentity.plist
rorkdevice tunnel start --udid DEVICE-UDID --identity selfIdentity.plist --stats-interval 30
rorkdevice tunnel start --udid DEVICE-UDID --identity selfIdentity.plist --reconnect
rorkdevice tunnel start --udid DEVICE-UDID --identity selfIdentity.plist --reconnect --exit-when-stdin-closes
```

`image mount` and `image auto` need only a Lockdown route, such as `--udid`.
When the image's `BuildManifest.plist` has no personalized identity for the
device, as for an iPhone released after the image, they install the image's
Cryptex1 identity through cryptexd instead. That needs a Cryptex1 identity
whose chip, type, and product class match the ones cryptexd reports for the
device. Without one, the command fails with an error naming the board or
Cryptex1 values the image does not support, and installs nothing. cryptexd is
reachable only through Remote Service Discovery, so the command opens a
CoreDevice tunnel for the install and closes it afterwards, alongside any
tunnel already running for the device. The Restore directory must then contain
each Cryptex1 file at the path its manifest entry names, relative to the
Restore directory. Those files are the cryptex disk image and its
`.cryptex_info`, `.root_hash`, and `.trustcache` files. A refusal from cryptexd
fails with the `cryptexd` failure code.

Direct/tunnel Lockdown endpoints can be selected explicitly:

```bash
rorkdevice info --host 10.7.0.1 --port 62078 --pairing-record pairing.plist
```

```text
USAGE: rorkdevice <subcommand>

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.

SUBCOMMANDS:
  list                    List devices reported by local usbmuxd.
  watch                   Watch usbmux device attach and detach events.
  info                    Print basic Lockdown device information.
  pairing                 Manage the host pairing used by Lockdown.
  developer-mode          Prepare Developer Mode setup on an iOS device.
  image                   Manage personalized Developer Disk Images.
  companions              Inspect paired companion devices.
  apps                    Manage installed apps.
  files                   Manage files through AFC or HouseArrest.
  install                 Install an IPA.
  uninstall               Uninstall an app by bundle identifier.
  launch                  Launch an installed app.
  terminate               Terminate a running app.
  profiles                Manage provisioning profiles.
  remote-pairing          Manage the identity used by CoreDevice remote pairing.
  tunnel                  Open and expose CoreDevice packet tunnels.

  See 'rorkdevice help <subcommand>' for detailed help.
```

The install command stages an IPA with AFC and asks InstallationProxy to install
the staged package:

```text
USAGE: rorkdevice install [--udid <udid>] [--host <host>] [--port <port>] [--pairing-record <pairing-record>] <ipa-path> --bundle-identifier <bundle-identifier>

ARGUMENTS:
  <ipa-path>              IPA path.

OPTIONS:
  --udid <udid>           Device UDID. Defaults to the first discovered device.
  --host <host>           Direct Lockdown host. When provided, usbmuxd
                          discovery is skipped.
  --port <port>           Direct Lockdown port. (default: 62078)
  --pairing-record <pairing-record>
                          Existing Lockdown pairing record plist.
  --bundle-identifier <bundle-identifier>
                          Bundle identifier for the IPA.
  --version               Show the version.
  -h, --help              Show help information.
```

## Development

```bash
swift test
swift run rorkdevice --help
```

Physical-device checks should be opt-in and must not run in normal CI unless
the required device and pairing record are available.

Run the release smoke test against a paired device with:

```bash
RORK_DEVICE_PHYSICAL_SMOKE=1 \
RORK_DEVICE_PAIRING_RECORD=/path/to/pairing.plist \
RORK_DEVICE_PROFILE=/path/to/Profile.mobileprovision \
RORK_DEVICE_IPA=/path/to/App.ipa \
RORK_DEVICE_BUNDLE_ID=com.example.app \
swift test --filter PhysicalDeviceSmokeTests
```

Set `RORK_DEVICE_UDID` as well when more than one device is visible through
local `usbmuxd`.

## License

rork-device is licensed under the Apache License 2.0. See [LICENSE](LICENSE).
