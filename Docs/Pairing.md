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
```

`pairing establish` creates a new host identity, shows the Trust dialog on
the device and waits up to `--trust-timeout` seconds (120 by default) for an
answer. When the device accepts, the record is saved to usbmuxd and to
rorkdevice's own copy, described below. It works with a USB device only.

`pairing validate` opens a Lockdown session with the stored record and checks
that the session reaches the device you selected. It does not show the Trust
dialog. Use it to test a record before relying on it.

`pairing export` writes the complete stored record as an XML property list,
to standard output or to `--output`. Pass that file to `--pairing-record` to
connect without usbmuxd, for example over `--host` and `--port`. The file
holds the host's private key, and `--output` writes it with your default file
permissions. Keep it where only you can read it.

To undo a pairing, run `rorkdevice pairing remove`. It asks the device to forget this computer first, and then
deletes rorkdevice's copy and the record usbmuxd stores. If the device
refuses, both records stay so you can try again.

Two more commands help in special cases.

- `pairing enable-wireless` turns on Wi-Fi connections for the paired host,
  like "Show this iPhone when on Wi-Fi" in Finder. Run it over USB.
- `pairing diagnose` runs Lockdown TLS compatibility checks with the stored
  record and does not change the pairing. Add `--json` for a report.

### rorkdevice's own copy

`pairing establish` also keeps rorkdevice's own copy of each pairing record
it creates, readable only by the current user. On macOS the copy lives in
`~/Library/Application Support/rorkdevice/pairing-records`, and on Windows in
`%LOCALAPPDATA%\rorkdevice\pairing-records`. There is one property-list file
per device, named after its UDID.

Later commands use this copy before the record usbmuxd holds. That keeps a
pairing working when Apple Mobile Device Service on Windows refuses to store
or return the record. If usbmuxd refuses to store a new record,
`pairing establish` still succeeds with the copy, and prints a warning on
standard error that tools reading only from usbmuxd cannot use this pairing.
If the copy cannot be saved, the command warns and goes on with usbmuxd.

The copy wins over usbmuxd because it is the record this computer paired
last. If an older copy can still be read but `pairing establish` can neither
replace nor remove it, the command fails and names the file, because later
commands would keep loading that old record. An older copy that cannot be
read is skipped, and lookups fall back to usbmuxd. Delete the file and run the commands again. If usbmuxd also refuses
the new record, the command fails with the usbmuxd error and does not name
the file. The old copy can still be there in that case. It is the file named
after the device's UDID in the `pairing-records` directory above.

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

A plain `DeviceClient()` keeps records only in usbmuxd. To keep a copy the
way the CLI does, pass a store:

```swift
let client = DeviceClient(
    hostPairingRecordStore: try HostPairingRecordStore.currentUser()
)
```

With a store, `pair(with:)` saves the record to both places and reports a
failed save through `.hostPairingRecordNotSaved` or
`.usbmuxPairingRecordNotSaved` progress. `pairingRecord(for:)` returns the
copy when there is one, and `unpair(from:)` removes it too.
`PairingRecord.load(from:)` reads an exported file.

## Remote-pairing identity

`tunnel start` and the trust APIs take an identity file:

```sh
rorkdevice tunnel start --identity remote-pairing.plist
```

`tunnel start` creates the file the first time with a new Ed25519 identity,
and reuses it after that. It holds a private key, so it is written with owner-only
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
already running. It reads the identity file and does not create one, so the
file must already exist:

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

Here `network` is a `CoreDeviceUserspaceNetwork`. Any other `DeviceTransport`
that reaches the tunnel works too, but it has no `configuration`, so pass the
tunnel's RSD port as `discoveryPort` yourself. [Tunnels](Tunnels.md) shows the
whole sequence.
