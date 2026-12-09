# Pairing

A device talks to a computer only after it trusts it. rork-device deals with
two kinds of trust.

- The **host pairing** lets Lockdown open sessions with this computer. It is
  the trust the Trust dialog grants, and every Lockdown command needs it.
  usbmuxd stores the record, so a device that already trusts this computer
  through Finder or another tool works right away.
- The **remote-pairing identity** lets CoreDevice open its tunnel and services.
  `rorkdevice` keeps it in a property-list file you choose.

## Host pairing

```sh
rorkdevice pairing establish
rorkdevice pairing validate
rorkdevice pairing export --output pairing.plist
rorkdevice pairing remove
```

`pairing establish` creates a new host identity, shows the Trust dialog on
the device and waits up to `--trust-timeout` seconds (120 by default) for an
answer. When the device accepts, usbmuxd saves the record. It works with a
USB device only.

`pairing validate` opens a Lockdown session with the stored record and checks
that the session reaches the device you selected. It does not show the Trust
dialog. Use it to test a record before relying on it.

`pairing export` writes the complete stored record as an XML property list,
to standard output or to `--output`. Pass that file to `--pairing-record` to
connect without usbmuxd, for example over `--host` and `--port`.

`pairing remove` asks the device to forget this computer first, and then
deletes the record usbmuxd stores. If the device refuses, the host record
stays so you can try again.

Two more commands help in special cases.

- `pairing enable-wireless` turns on Wi-Fi connections for the paired host,
  like "Show this iPhone when on Wi-Fi" in Finder. Run it over USB.
- `pairing diagnose` runs Lockdown TLS compatibility checks with the stored
  record and does not change the pairing. Add `--json` for a report.

### In Swift

```swift
let client = DeviceClient()
guard let device = try await client.discoverDevice(identifier: udid) else {
    throw RorkDeviceError.deviceNotFound(identifier: udid, usbOnly: false)
}

let pairingRecord = try await client.pair(with: device) { progress in
    if progress == .waitingForUserConfirmation {
        print("Tap Trust on the device.")
    }
}
```

`client.pairingRecord(for:)` reads the record usbmuxd stores, and
`PairingRecord.load(from:)` reads an exported file. `client.unpair(from:)`
removes trust the way `pairing remove` does.

## Remote-pairing identity

`tunnel start` and the trust APIs take an identity file:

```sh
rorkdevice tunnel start --identity remote-pairing.plist
```

The file is created the first time with a new Ed25519 identity, and reused
after that. It holds a private key, so it is written with owner-only
permissions. Keep one identity per computer and keep the file. The device
remembers the identity, and a new one needs a new approval.

The first tunnel with a new identity asks the device to trust it. The device
shows a prompt and may ask for the passcode. Later tunnels verify the stored
identity without a prompt.

### Diagnosing remote pairing

```sh
rorkdevice remote-pairing diagnose --identity remote-pairing.plist --json
```

`remote-pairing diagnose` opens a fresh CoreDevice tunnel over USB, runs the
trust check and stops there. Its report lists each phase and the final error
without secrets. Some failures come before the report starts, such as a
missing USB device or an unreadable identity file. Those end with a plain
error even with `--json`. `--refresh-lockdown-pairing` replaces the host pairing first,
which shows the Trust dialog on the device.

`remote-pairing trust` runs only the trust step, against a tunnel that is
already running:

```sh
rorkdevice remote-pairing trust \
  --identity remote-pairing.plist \
  --device-address fd01:172:3c68::1 \
  --discovery-port 54130 \
  --gateway-port 60106
```

It prints `Remote-pairing identity is trusted.` once the device accepts the
identity.

### In Swift

```swift
let identity = try RemotePairingIdentity.loadOrCreate(
    at: URL(fileURLWithPath: "remote-pairing.plist")
)
try await RemotePairingTrust.establishIfNeeded(
    for: identity,
    using: network,
    discoveryPort: network.configuration.serviceDiscoveryPort
)
```

`network` is a `CoreDeviceUserspaceNetwork` or any other `DeviceTransport`
that reaches the tunnel. [Tunnels](Tunnels.md) shows the whole sequence.
