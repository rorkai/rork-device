# Platforms

| Host | Status |
| --- | --- |
| macOS 13 or later | Supported. Release archive, CI tests. |
| Windows x64 | Supported. Release archive, CI tests. |
| iOS 16 or later | The library builds, for apps such as Network Extension providers. |
| Browser (WASI) | `RorkDeviceWeb`, with Swift 6.3 or newer. See [WebUSB](WebUSB.md). |
| Linux | Not tested. The code uses the same usbmuxd socket as macOS, but no CI job builds it and no release archive ships. |

The macOS and iOS minimums come from the `platforms` field in
`Package.swift`. Swift Package Manager does not use that field for Windows.

## How rorkdevice finds devices

On macOS and other POSIX hosts, rork-device talks to usbmuxd through the Unix
socket at `/var/run/usbmuxd`. On Windows it talks to Apple's device service
at `127.0.0.1:27015`. Apple's device software for Windows installs that
service.

## Windows

The release archive `rorkdevice-windows-x64.zip` holds `rorkdevice.exe` and
the license notices. The executable has its Swift libraries built in, but it
still needs the x64 Microsoft Visual C++ runtime. If Windows reports that
`MSVCP140.dll` or `VCRUNTIME140.dll` is missing, install the current
Microsoft Visual C++ Redistributable. The Windows SDK the build uses has no
static variant of that runtime, so it cannot be built into the executable.

## Direct remote-pairing tunnels

`RemotePairingTunnel` needs Apple's Network and Security frameworks, so
`RemotePairingTunnel.isSupported` is false on Windows and Linux, and
`connect` throws `RorkDeviceError.secureSessionUnsupported` before opening a
connection. The userspace route that `rorkdevice tunnel start` uses does not
depend on these frameworks. See [Tunnels](Tunnels.md).

## Verifying a download

Every release publishes `checksums.txt` next to its archives. On macOS,
check an archive before unpacking it:

```sh
shasum -a 256 -c checksums.txt --ignore-missing
```

Keep the archive's published name. The command skips files it cannot find,
so make sure the output has a line such as
`rorkdevice-macos-universal.zip: OK`.

On Windows, compare the output of
`Get-FileHash rorkdevice-windows-x64.zip -Algorithm SHA256` with the line for
that archive in `checksums.txt`.
