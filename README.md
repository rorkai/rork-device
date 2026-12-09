<h1 align="center">rork-device</h1>

<div align="center">

**Talk to iPhones and iPads from Swift, without Xcode in the loop.**<br>
A Swift package and the `rorkdevice` CLI, for macOS, Windows and the browser.

[![Swift](https://img.shields.io/badge/Swift-6.1%2B-orange.svg?style=flat-square)](Package.swift)
[![SwiftPM](https://img.shields.io/badge/SwiftPM-supported-brightgreen.svg?style=flat-square)](Package.swift)
[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg?style=flat-square)](LICENSE)

[Install](#install) · [Quick start](#quick-start) · [Use the library](#use-the-library) · [Documentation](#going-deeper) · [Contributing](CONTRIBUTING.md)

</div>

## Overview

rork-device speaks the protocols a Mac uses to manage a connected iPhone. It
finds devices through usbmux, the host service that lists connected devices and
carries connections to them. It then opens a session with Lockdown, the service
on the device that checks the pairing and starts the other services. With it
you can install and remove apps, launch and stop them, move files, manage
provisioning profiles, pair a new device and mount a Developer Disk Image.

It is for people who build developer tools, such as build systems, device
farms, test runners, and desktop or web apps that put an app on a physical
device. The `RorkDevice` library gives a Swift app the same operations as
the CLI. The optional `RorkDeviceWeb` library brings pairing, app listing,
file transfer and installs to a browser over WebUSB.

The package is written from scratch in Swift as a clean-room
implementation. It does not wrap another device library.

## Install

### The CLI

Each [release](https://github.com/rorkai/rork-device/releases) ships a
universal macOS binary and a Windows x64 binary. On macOS:

```sh
curl -fsSLO https://github.com/rorkai/rork-device/releases/latest/download/rorkdevice-macos-universal.zip
unzip rorkdevice-macos-universal.zip -d rorkdevice
./rorkdevice/rorkdevice --version
```

Then move `rorkdevice/rorkdevice` to a directory on your `PATH`.

On Windows, download `rorkdevice-windows-x64.zip` from the same release and
put `rorkdevice.exe` on your `PATH`. [Platforms](Docs/Platforms.md) covers
what Windows needs and how to check a download against `checksums.txt`.

To build from source, clone the repository and run
`swift build -c release --product rorkdevice`. The binary lands in
`.build/release/rorkdevice`.

### The library

Add the package to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/rorkai/rork-device.git", from: "0.9.41"),
]
```

Then add the product to the target that talks to devices:

```swift
.product(name: "RorkDevice", package: "rork-device")
```

The package needs Swift 6.1 or newer. `RorkDeviceWeb` appears only with Swift
6.3 or newer. See [WebUSB](Docs/WebUSB.md).

## Quick start

Plug in an iPhone that trusts this computer and run:

```sh
rorkdevice list
rorkdevice info
rorkdevice apps list
```

`info` prints the device's identity:

```text
UDID: 00008140-000000000000001C
Name: iPhone
Product: iPhone17,2
Version: 26.7.1
Build: 23H30
```

`list` shows every device. `info`, `apps` and the other commands that work on
one device pick the first device they find, so pass `--udid` when more than one
is attached. For the pairing record, they use the copy rorkdevice kept when it
paired the device, or else the record usbmuxd stores. `launch` and `terminate`
reach the device through a [tunnel](Docs/Tunnels.md) instead, so you choose the
device when you start the tunnel. If the device has never trusted this
computer, run `rorkdevice pairing establish` and tap Trust on the device.

Install and remove an app:

```sh
rorkdevice install App.ipa --bundle-identifier com.example.app
rorkdevice uninstall com.example.app
```

Many commands take `--json` for scripting. The [CLI reference](Docs/CLI.md)
lists every command.

## Use the library

The same steps in Swift:

```swift
import RorkDevice

let client = DeviceClient()
guard let device = try await client.discoverDevices().first else {
    throw RorkDeviceError.deviceNotFound(identifier: nil, usbOnly: false)
}
let pairingRecord = try await client.pairingRecord(for: device.identifier)
let session = try await client.connect(to: device, using: pairingRecord)
defer { session.close() }

let info = try await session.fetchDeviceInfo()
print(info.deviceName ?? "Unnamed device", info.productVersion ?? "")

for app in try await session.installedApplications() {
    print(app.bundleIdentifier ?? "", app.displayName ?? "")
}
```

[The library guide](Docs/Library.md) covers app installation with progress,
files, provisioning profiles, device events and error handling.

## Features

- **Apps.** List, install, uninstall, launch and terminate apps, with install
  progress and typed errors.
- **Files.** Read and write the media area through AFC, and an app's Documents
  or full container through HouseArrest.
- **Pairing.** Create, export, validate and remove the host pairing, and
  enable Wi-Fi connections for a paired device.
- **CoreDevice tunnels.** Open the device's CoreDevice tunnel without root or
  a system network interface, and reach the services that need it.
- **Developer Disk Images.** Mount personalized images, including on devices
  released after the image.
- **Supervision.** With `--reconnect`, a tunnel reopens by itself when it
  drops and reports each step as a newline-delimited JSON event. Failures
  have stable codes that scripts can match. See
  [Docs/Failures.md](Docs/Failures.md) for where they appear.
- **Browser.** Pair a device, browse apps, move files and install apps from a
  web page over WebUSB.

## Going deeper

- [Docs/CLI.md](Docs/CLI.md) is the command reference and explains how a
  command picks its device and route.
- [Docs/Library.md](Docs/Library.md) is the Swift API guide.
- [Docs/Pairing.md](Docs/Pairing.md) covers host pairing and the
  remote-pairing identity that CoreDevice uses.
- [Docs/Tunnels.md](Docs/Tunnels.md) covers `tunnel start`, its events,
  serving mode, and the tunnel APIs.
- [Docs/DeveloperDiskImages.md](Docs/DeveloperDiskImages.md) covers mounting
  Developer Disk Images.
- [Docs/Failures.md](Docs/Failures.md) lists the machine-readable failure
  codes.
- [Docs/WebUSB.md](Docs/WebUSB.md) covers `RorkDeviceWeb`.
- [Docs/Platforms.md](Docs/Platforms.md) covers supported hosts, Windows and
  release downloads.
- [Docs/Development.md](Docs/Development.md) covers building, testing and the
  physical-device smoke test.
- [Docs/Roadmap.md](Docs/Roadmap.md) records what each release added and
  what is planned.

## Contributing

Bug reports and pull requests are welcome. Read
[CONTRIBUTING.md](CONTRIBUTING.md) first, because the clean-room rule decides
what sources you may learn from. Report security problems privately as
described in [SECURITY.md](SECURITY.md).

## License

rork-device is available under the [Apache License 2.0](LICENSE). Bundled
third-party code is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md),
with the full license texts in [ThirdPartyLicenses](ThirdPartyLicenses).
