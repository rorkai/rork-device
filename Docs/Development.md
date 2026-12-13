# Development

## Building and testing

You need Swift 6.1 or newer. On macOS, the toolchain that ships with Xcode
works.

```sh
swift build
swift test
swift run rorkdevice --help
```

`RorkDeviceWeb` and its tests build only with Swift 6.3 or newer.

The tests do not need a device. They run each protocol against fake service
peers and recorded fixtures. CI runs them on macOS and Windows for every pull
request, and also builds and checks the release binaries.

CI also checks spelling in US English. Run the same check with
[typos](https://github.com/crate-ci/typos) 1.53.0 from the repository root,
and add `-w` to fix what it reports. `_typos.toml` skips the bundled lwIP
sources and third-party licenses, and accepts protocol names such as UDID and
BUID as Apple spells them.

```sh
typos
```

## Layout

| Path | Contents |
| --- | --- |
| `Sources/RorkDevice` | The library. Each folder holds one protocol or service, such as `USBMux`, `Lockdown`, `AFC`, `InstallationProxy`, `RemotePairing`, `RemoteServices` and `CoreDevice`. The public entry points are in `Public`. |
| `Sources/RorkDeviceCLI` | The `rorkdevice` command, built with Swift Argument Parser. |
| `Sources/RorkDeviceWeb` | The WebUSB transport. |
| `Sources/RorkDeviceLwIP` | The TCP/IP stack for userspace tunnels, based on the bundled lwIP. |
| `Sources/RorkDevicePlatform` | Small C helpers for platform calls. |
| `Tests` | Unit and protocol tests for each target. |

## Testing against a device

`PhysicalDeviceSmokeTests` runs a release check against a real device. It
reads device information, installs a provisioning profile, copies the
installed profiles, installs an IPA and uninstalls it again. It is skipped
unless you opt in:

```sh
RORK_DEVICE_PHYSICAL_SMOKE=1 \
RORK_DEVICE_PAIRING_RECORD=/path/to/pairing.plist \
RORK_DEVICE_PROFILE=/path/to/Profile.mobileprovision \
RORK_DEVICE_IPA=/path/to/App.ipa \
RORK_DEVICE_BUNDLE_ID=com.example.app \
swift test --filter PhysicalDeviceSmokeTests
```

Set `RORK_DEVICE_UDID` too when usbmuxd reports more than one device. Use a
device you can afford to change. The test leaves the provisioning profile
installed. It removes the app at the end, but if a step fails after the
install, the app stays on the device. Check the device after a failed run.

## Releases

A release sets the version in two places. One is `RorkDevice.version` in
`Sources/RorkDevice/Public/RorkDevice.swift`, the value that
`rorkdevice --version` prints. The other is the `.package(url:from:)` line in
`README.md`. Pushing the release tag builds the macOS and Windows archives,
attaches them to the GitHub release and then adds `checksums.txt`.
