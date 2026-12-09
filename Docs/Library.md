# The RorkDevice library

`RorkDevice` gives a Swift program everything the CLI does. The
[README](../README.md#the-library) shows how to add it to a package. This page
walks through the main types. The doc comments in the source cover every
parameter.

Two types carry most of the work. `DeviceClient` finds devices and opens
sessions. `DeviceSession` runs the services on one device. It offers the same
methods whether it came over usbmux, a direct Lockdown address or a CoreDevice
tunnel, but a few need Lockdown. Over a tunnel, `fetchDeviceInfo()` returns
only the UDID, and `isDeveloperModeEnabled()` throws.

## Finding devices

```swift
import Foundation
import RorkDevice

let client = DeviceClient()
let devices = try await client.discoverDevices()

let udid = "00008140-000000000000001C"
guard let device = try await client.discoverDevice(identifier: udid) else {
    throw RorkDeviceError.deviceNotFound(identifier: udid, usbOnly: false)
}
```

`discoverDevices()` returns every route usbmux reports, so a device on USB and
Wi-Fi appears twice. `discoverDevice(identifier:)` picks one route for a UDID,
preferring USB.

A `Device` holds a usbmux connection ID that changes each time the device
attaches. Look the device up again after it detaches instead of keeping an
old value.

`deviceEvents()` streams attach and detach events:

```swift
for try await event in client.deviceEvents() {
    switch event {
    case .attached(let device):
        print("attached", device.identifier)
    case .detached(let identifier, _):
        print("detached", identifier ?? "unknown")
    }
}
```

## Opening a session

A Lockdown session needs a pairing record. Read the stored one:

```swift
let pairingRecord = try await client.pairingRecord(for: device.identifier)
let session = try await client.connect(to: device, using: pairingRecord)
defer { session.close() }
```

`pairingRecord(for:)` reads usbmuxd, or a copy that rorkdevice keeps if the
client was created with a `HostPairingRecordStore`. See
[Pairing](Pairing.md#in-swift). To use an exported file instead, load it with
`PairingRecord.load(from: URL(fileURLWithPath: "pairing.plist"))` and pass
that record to `connect(to:using:)`.

`client.connect(to:port:using:)` takes a host name instead of a `Device` and
connects to Lockdown directly. [Pairing](Pairing.md) covers creating a pairing
record, and [Tunnels](Tunnels.md) covers sessions over a CoreDevice tunnel.

## Device information

```swift
let info = try await session.fetchDeviceInfo()
print(info.deviceName ?? "", info.productType ?? "", info.productVersion ?? "")

let developerMode = try await session.isDeveloperModeEnabled()
```

`DeviceInfo.rawValues` keeps every scalar Lockdown value. For devices paired
with the phone, such as a watch, use `pairedCompanionDevices()`, and
`companionValue(_:forKey:on:)` to read a single registry value:

```swift
for companion in try await session.pairedCompanionDevices() {
    let displayName = try await session.companionValue(
        String.self,
        forKey: "VendorDisplayName",
        on: companion.udid
    )
    print(companion.udid, companion.name ?? "", displayName ?? "")
}
```

## Apps

```swift
let apps = try await session.installedApplications(matching: .user)

try await session.installApplication(
    at: URL(fileURLWithPath: "App.ipa"),
    bundleIdentifier: "com.example.app"
) { progress in
    print(progress.status, progress.percentComplete ?? -1)
}

try await session.uninstallApplication(bundleIdentifier: "com.example.app")
```

`installApplication` uploads the IPA to `/PublicStaging` and then installs it.
An overload takes the IPA as `Data`. When the device refuses, the error
carries an `InstallationError` with the device's error name. Its `resultCode`
is set only when the device sends one.

`launchApplication(bundleIdentifier:options:)` and
`terminateApplication(bundleIdentifier:)` need a session opened through a
CoreDevice tunnel. See [Tunnels](Tunnels.md#tunnels-in-swift).

## Files

```swift
let afc = try await session.openAFC()
let names = try await afc.directoryContents(at: "/Downloads")
try await afc.uploadFile(at: URL(fileURLWithPath: "notes.txt"), to: "/Downloads/notes.txt")
try await afc.downloadFile(from: "/Downloads/notes.txt", to: URL(fileURLWithPath: "copy.txt"))

let documents = try await session.openApplicationContainer(
    bundleIdentifier: "com.example.app",
    scope: .documents
)
```

`AFCClient` also has `fileInfo(at:)`, `makeDirectory(_:)`,
`movePath(from:to:)`, `removePath(_:ignoreMissing:)` and
`contentsOfFile(at:)`. Use `.container` as the scope for the whole app
container.

## Provisioning profiles

```swift
try await session.installProvisioningProfile(
    contentsOf: URL(fileURLWithPath: "Profile.mobileprovision")
)
let profiles = try await session.copyProvisioningProfiles()
try await session.removeProvisioningProfile(
    identifier: "00000000-0000-0000-0000-000000000000"
)
```

## Errors

Methods throw `RorkDeviceError` for device and protocol errors. To act on an
error without matching its message, classify it:

```swift
do {
    try await session.installApplication(
        at: URL(fileURLWithPath: "App.ipa"),
        bundleIdentifier: "com.example.app"
    )
} catch {
    let failure = RorkDeviceFailure(error)
    guard failure.code == .appLimitReached else {
        throw error
    }
    print("Remove an app first.")
}
```

[Failures](Failures.md) lists the codes.

## Secure sessions

Lockdown and some services switch to TLS partway through a connection.
`DeviceClient` does that through a `SecureSessionUpgrader`. The default,
`DefaultSecureSessionUpgrader`, uses SwiftNIO SSL. Pass your own to
`DeviceClient(secureSessionUpgrader:)` to use a different TLS stack.
