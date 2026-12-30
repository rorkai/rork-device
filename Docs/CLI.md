# The `rorkdevice` CLI

`rorkdevice` groups its commands by the job they do. Run
`rorkdevice <command> --help` for the full option list of any command. This
page explains how commands choose a device and shows the common uses of each
group.

## Choosing a device and a route

Commands that talk to a device share the same connection options. Without
any of them, a command asks usbmuxd for its devices, takes the first one, and
uses the pairing record rorkdevice kept when it paired that device, or else
the record usbmuxd stores. [Pairing](Pairing.md#rorkdevices-own-copy)
explains the copy.

| Option | Effect |
| --- | --- |
| `--udid <udid>` | Use this device instead of the first one. |
| `--pairing-record <path>` | Use this pairing record instead of the stored one. |
| `--host <host>` and `--port <port>` | Connect to Lockdown directly and skip usbmuxd. Needs `--pairing-record`. The port defaults to 62078. |
| `--userspace-device-address`, `--userspace-gateway-port` and `--remote-service-discovery-port` | Reach the device through a gateway that `rorkdevice tunnel start` already runs. `--userspace-gateway-host` defaults to `127.0.0.1`. |

`--udid` and `--host` cannot be combined, and the gateway options cannot be
combined with any of the Lockdown options. `launch` and `terminate` need the
gateway options, because the CoreDevice app service is only reachable through
a tunnel. `tunnel start`, the `image` commands and the `pairing` commands
need a Lockdown route. `pairing establish`, `pairing export`,
`pairing remove` and `remote-pairing diagnose` select a device only with
`--udid`, and they consider only devices attached over USB. Without `--udid`
they choose the first USB device, and a device reachable only over Wi-Fi is
not found even when `--udid` names it. `remote-pairing diagnose` also needs
`--identity`. [Tunnels](Tunnels.md) explains how to get the gateway values.

usbmux gives a device a new connection ID each time it attaches, so
`rorkdevice` looks the device up again at the start of every command.

## Devices

```sh
rorkdevice list
rorkdevice list --usb
rorkdevice list --details --json
rorkdevice watch --json
```

`list` prints one UDID per line. A device reachable over both USB and Wi-Fi
appears once for each route. `--json` prints an array of UDIDs.
`--details --json` prints objects with `udid`, `properties`, and
`connectionType` (`usb` or `network`) when usbmux reports one. Treat
`connectionType` as optional. `properties` holds the device properties usbmux
reports, with every value as a string. Numbers become strings, so a
`ProductID` of 1234 appears as `"1234"`, and nested values are left out. The
`properties` in `watch` events follow the same rule.

`watch` runs until interrupted and prints one line per attach or detach.
With `--json` each line is an object with `event` set to `attached` or
`detached`. Attach events carry `udid` and `properties`, and also
`connectionType` when usbmux reports one. Detach events carry `udid` only
when usbmux reports it. Treat the fields usbmux leaves out as optional.

## Device information

```sh
rorkdevice info
rorkdevice info --json
rorkdevice companions list --json
rorkdevice developer-mode status
rorkdevice developer-mode reveal
```

`info` prints the UDID, name, product type, OS version and build. With
`--json` it prints every scalar value Lockdown returns. `companions list`
shows devices paired with the phone, such as an Apple Watch.

`developer-mode status` prints `enabled` or `disabled`, or `true` or `false`
with `--json`. `developer-mode reveal` makes the Developer Mode switch appear
in Settings > Privacy & Security. It does not turn Developer Mode on or
restart the device. The user finishes that on the device.

## Apps

```sh
rorkdevice apps list
rorkdevice apps list --type all --json
rorkdevice install App.ipa --bundle-identifier com.example.app
rorkdevice uninstall com.example.app
```

`apps list` shows user apps by default. `--type` also accepts `system`,
`internal` and `all`. With `--json` each entry can carry `bundleIdentifier`,
`displayName`, `version` and `buildVersion`. A field is left out when the
device does not report it.

`install` uploads the IPA to `/PublicStaging` through AFC and asks
InstallationProxy to install it from there.

`launch` and `terminate` run through a tunnel:

```sh
rorkdevice launch com.example.app --kill-existing \
  --arg --diagnostic --env EXAMPLE_MODE=test \
  --userspace-device-address fd92:fbe0:acf3::2 \
  --userspace-gateway-port 60112 \
  --remote-service-discovery-port 54130
rorkdevice terminate com.example.app \
  --userspace-device-address fd92:fbe0:acf3::2 \
  --userspace-gateway-port 60112 \
  --remote-service-discovery-port 54130
```

`launch` prints the new process ID. `--arg` and `--env` may be repeated.
Both need a mounted Developer Disk Image. See
[Developer Disk Images](DeveloperDiskImages.md).

## Files

```sh
rorkdevice files list /
rorkdevice files info /PublicStaging --json
rorkdevice files pull /Downloads/report.txt report.txt
rorkdevice files push notes.txt /Downloads/notes.txt
rorkdevice files mkdir /Downloads/logs
rorkdevice files mv /Downloads/notes.txt /Downloads/old-notes.txt
rorkdevice files rm /Downloads/old-notes.txt
```

Without other options the `files` commands work on the media area that AFC
exposes. Add `--bundle-identifier com.example.app` to work in that app's
Documents directory, and `--container` to work in its whole container. The
device allows this only for some apps and refuses the rest.

## Provisioning profiles

```sh
rorkdevice profiles install Profile.mobileprovision
rorkdevice profiles copy --output-directory Profiles
rorkdevice profiles remove 00000000-0000-0000-0000-000000000000
```

`profiles copy` writes every installed profile into the directory. Add
`--legacy` for iOS 9.2.1 and older.

## Pairing, tunnels and disk images

These groups have their own pages.

- `pairing` and `remote-pairing` are in [Pairing](Pairing.md).
- `tunnel start` is in [Tunnels](Tunnels.md).
- `image` is in [Developer Disk Images](DeveloperDiskImages.md).

## Scripting

Commands with `--json` write one JSON document, or one JSON object per line
for streams, to standard output. `install` and `uninstall` print their
progress on standard output too. Each line is written as soon as it is
printed, even when standard output is a pipe or a file. Progress from
`pairing` and `tunnel` goes to standard error. A failed command exits with a
non-zero status and prints `Error: <message>` on standard error. Set
`RORKDEVICE_FAILURE_FORMAT=json` to also get a machine-readable failure line,
described in [Failures](Failures.md).
