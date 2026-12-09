# Machine-readable failures

A program that runs `rorkdevice` should not parse English error text.
Every failure also has a stable `code`, so the program can decide what to do
from that instead.

## Where failures appear

- Any command run with `RORKDEVICE_FAILURE_FORMAT=json` in its environment
  prints one extra line on standard error when it fails, after the usual
  error text. Without the variable the output does not change.
- `tunnel start --reconnect` adds a `failure` object to its `tunnel-lost` and
  `re-establishing` events.
- `tunnel start --serve` adds a `failure` object to the reply of every failed
  request. A line that is not a valid request gets an `op-error` reply with
  an `error` message and no `failure`.

```console
$ RORKDEVICE_FAILURE_FORMAT=json rorkdevice info --udid 00008150-TEST
Error: No matching device found.
{"failure":{"code":"device-not-found","details":{"deviceIdentifier":"00008150-TEST"},"message":"No matching device found."}}
```

In Swift, `RorkDeviceFailure(error)` classifies any thrown error.

## The failure object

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

`code` and `message` are always present, and `message` is the text the CLI
prints. `details` appears when the error carries typed values. The possible
fields are `deviceIdentifier`, `streamIdentifier`, `http2ErrorCode`, `status`,
`deviceErrorCode`, `rejectionCode`, `retryAfterMilliseconds`, `port`,
`serviceName`, `installationResultCode` and `usbmuxOperation`. `cause`
appears when the failure reports an earlier one, such as the tunnel loss
behind a request that waited too long.

A code keeps its meaning across releases, and new codes may be added. Treat a
code you don't know like `unknown`. `RorkDeviceFailure` is `Codable`, and
decoding a code from a newer release gives `.unknown`.

## Codes

`RorkDeviceFailure.Code` lists every code. These are the ones callers usually
act on.

| Code | Meaning |
| --- | --- |
| `device-not-found` | No attached device matched the selection. |
| `device-disconnected` | usbmux reported the device gone while opening a connection. |
| `device-locked` | Unlock the device first. |
| `connection-closed` | The peer closed or reset the connection, or a closing tunnel did. |
| `stream-reset` | The device reset a RemoteXPC HTTP/2 stream. |
| `timeout` | An operation inside `rorkdevice` ran past its deadline. |
| `tunnel-unavailable` | A served request outlived the tunnel's absence. `cause` says why the tunnel was down. |
| `trust-not-recognized` | The device does not know the remote-pairing identity. |
| `pairing-approval-incomplete` | The user declined the trust prompt or did not finish the passcode step. |
| `service-not-advertised` | The device does not offer `details.serviceName`. |
| `cryptexd` | cryptexd refused a Developer Disk Image install. |
| `app-limit-reached` | The device already holds as many apps as a free developer account allows. |
| `provisioning-profile-rejected` | No valid provisioning profile allows the app on this device. |
| `os-version-too-low` | The app needs a newer OS than the device runs. |
| `installation-failed` | Any other InstallationProxy error. |
| `invalid-input` | The command line or request was invalid. |
| `unknown` | No more specific code applies. |

### Notes on some codes

After `device-disconnected`, look the device up again before retrying. usbmux
gives a device a new connection ID each time it attaches, so a `Device` found
before the detach cannot reach the device afterwards. `rorkdevice` looks the
device up at the start of every command and every reconnect attempt.

A device that detaches while a connection is open reports
`connection-closed`, because the closed socket does not say why. During a
long transfer, treat `connection-closed` as a possible disconnect.

`service-not-advertised` for `com.apple.coredevice.appservice` usually means
no Developer Disk Image is mounted. Mount one with `image mount` or
`image auto`, and when the result has `requiresTunnelRestart`, start a new
tunnel before retrying. See [Developer Disk Images](DeveloperDiskImages.md).

InstallationProxy failures carry the device's error name in
`details.deviceErrorCode`, such as `ApplicationVerificationFailed`, and its
result code in `details.installationResultCode` as an unsigned integer.
`0xE8008015`, for example, appears as `3892346901`. The codes come from what
the device sent and never from the wording of its message. `app-limit-reached`
means result `0xE8008021`, `provisioning-profile-rejected` means result
`0xE8008015`, and `os-version-too-low` means error `DeviceOSVersionTooLow`.
Everything else is `installation-failed`, so match `deviceErrorCode` and
`installationResultCode` for those.

When usbmuxd or Apple Mobile Device Service refuses `Connect`, `Listen`,
`ReadPairRecord`, `SavePairRecord` or `DeletePairRecord`, the failure names
the refused request in `details.usbmuxOperation` and gives its result code in
`details.status`. Other usbmux replies that rorkdevice cannot use, such as a
`ReadBUID` reply without a BUID, are `protocol-violation` without these
fields.

```json
{"code":"transport","details":{"status":2,"usbmuxOperation":"ReadPairRecord"},"message":"usbmuxd refused to read the pairing record for this device because it stores none (code 2)."}
```

Read `status` together with the request and the host. The same number can
mean different things for two requests, and Apple Mobile Device Service on
Windows answers pairing-record requests with Win32 error codes, which
Microsoft documents. There, 22 is `ERROR_BAD_COMMAND`, which the service
returns to `ReadPairRecord` for several seconds after a record is saved, and
183 is `ERROR_ALREADY_EXISTS`. `device-disconnected` is the only usbmux
result with its own code.
