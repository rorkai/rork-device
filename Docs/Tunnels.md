# CoreDevice tunnels

Newer device services, such as launching and terminating apps, are reachable
only through a CoreDevice tunnel. The tunnel is a private IPv6 link to the
device. Remote Service Discovery (RSD) runs on that link and lists the
services the device offers.

rork-device runs the tunnel in user space. It needs no root access and
creates no system network interface. Instead it runs its own small TCP/IP
stack and exposes the device's services through a local gateway port.

## Starting a tunnel

```sh
rorkdevice tunnel start --identity remote-pairing.plist
```

The command connects over Lockdown, opens the tunnel, checks the
remote-pairing identity in `remote-pairing.plist`, and then prints one JSON
line on standard output:

```json
{"event":"ready","address":"fd92:fbe0:acf3::2","rsdPort":54130,"udid":"00008140-000000000000001C","userspaceTun":true,"userspaceTunHost":"127.0.0.1","userspaceTunPort":60112,"identityPath":"/Users/me/remote-pairing.plist","mtu":4000}
```

`address` is the device inside the tunnel, `rsdPort` is its RSD port, and
`userspaceTunHost` and `userspaceTunPort` are the local gateway. Pass them to
other commands:

```sh
rorkdevice launch com.example.app \
  --userspace-device-address fd92:fbe0:acf3::2 \
  --userspace-gateway-port 60112 \
  --remote-service-discovery-port 54130
```

The tunnel runs until it drops or the process is stopped. Progress messages
go to standard error, prefixed with `rorkdevice:`. If the identity file does
not exist, it is created and the device asks the user to trust it. See
[Pairing](Pairing.md).

| Option | Effect |
| --- | --- |
| `--udid`, `--pairing-record`, `--host`, `--port` | Choose the device and the Lockdown route, as in the [CLI reference](CLI.md#choosing-a-device-and-a-route). |
| `--gateway-host` | Local address for the gateway. Defaults to `127.0.0.1`. |
| `--gateway-port` | Local gateway port. `0`, the default, picks a free port. |
| `--mtu` | Largest IPv6 packet to request from the device. Defaults to 4000 and must be at least 1280. The device may grant less, and `mtu` in the `ready` event is the granted value. |
| `--stats-interval` | Print a `Tunnel stats:` line with packet and TCP counters to standard error every N seconds. |
| `--reconnect` | Keep running when the tunnel drops. See below. |
| `--exit-when-stdin-closes` | Exit when standard input reaches end-of-file. |
| `--serve` | Accept requests on standard input. Needs `--reconnect`. |

The gateway has no authentication. Anyone who can reach it can reach the
device's services, so keep it on loopback.

## Reconnecting

With `--reconnect`, a lost tunnel no longer ends the process. `rorkdevice`
opens a new one and reports each step as a JSON line on standard output.

| Event | Meaning |
| --- | --- |
| `ready` | The tunnel accepts connections. It repeats after every new tunnel, with that tunnel's values. |
| `waiting-for-trust` | The device is showing the trust prompt for the identity. Give the user time to answer. |
| `tunnel-lost` | A ready tunnel died. `reason` is the error message and `failure` its [classification](Failures.md). |
| `re-establishing` | The next attempt is scheduled. It carries `attempt`, `delayMs`, `reason` and `failure`. |

Retries back off from one second, doubling up to a minute. The schedule
starts over after each tunnel that reached `ready`. When the device detaches
and attaches again, the next attempt starts at once. A locked device is
retried at least every ten seconds, so the tunnel comes back soon after the
user unlocks it.

A new tunnel keeps the previous gateway port when that port is still free.
The device address and RSD port change, so always use the values from the
latest `ready` event. The process still exits on problems a retry cannot
fix, such as invalid options or an unreadable identity file.

## Running under a supervisor

A program that starts `rorkdevice tunnel start` as a child process should
pass `--exit-when-stdin-closes` and keep a pipe open to the child's standard
input. When the parent exits or crashes, the pipe closes, and the tunnel
shuts down within about five seconds. That way a tunnel does not outlive the
program that started it. Serving mode adds one exception, described below.

### Serving requests

With `--serve` (and `--reconnect`), the process also reads requests from
standard input, one JSON object per line, and replies on standard output.
Every request carries an `id` that the reply repeats. The `ready` event then
lists the accepted operations in `capabilities`.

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

`run` runs an ordinary `rorkdevice` command inside the tunnel process and
returns what it would have printed in `output`. It reuses the tunnel's RSD
session, so it skips starting a new process and a new discovery handshake.
It accepts the `apps`, `files`, `info`, `install`, `launch`, `profiles`,
`terminate` and `uninstall` commands. It rejects any device or route option,
because the command always runs against the tunnel's device. `apps-list`
returns the same entries as `apps list --json`.

A request that arrives while the tunnel is down waits up to thirty seconds
for the next `ready`, and then fails with the last failure. The reply to a
failed request has `"ok":false`, an `error` message and a `failure` object:

```text
<- {"id":"5","event":"op-result","ok":false,"error":"RemoteXPC reset HTTP/2 stream 3 with error code 5.","failure":{"code":"stream-reset","message":"RemoteXPC reset HTTP/2 stream 3 with error code 5.","details":{"streamIdentifier":3,"http2ErrorCode":5}}}
```

An unknown operation gets a reply with `"ok":false`. Lines that are not valid
UTF-8 are skipped without a reply. So are lines that are empty or hold only
spaces, tabs and other Unicode space characters, such as a no-break space. Any other line that is not a valid request gets an
`op-error` reply. That includes a line holding only a carriage return. None
of these stop the process.

End-of-file on standard input also stops a serving process, but it first
cancels the requests still running and waits for them to end. The
five-second limit starts only after that, so a request stuck waiting on the
device can keep the process alive.

## Tunnels in Swift

The library runs the same tunnel inside your process:

```swift
import Foundation
import RorkDevice

let client = DeviceClient()
guard let device = try await client.discoverDevices().first else {
    throw RorkDeviceError.deviceNotFound(identifier: nil, usbOnly: false)
}
let pairingRecord = try await client.pairingRecord(for: device.identifier)
let session = try await client.connect(to: device, using: pairingRecord)
let identity = try RemotePairingIdentity.loadOrCreate(
    at: URL(fileURLWithPath: "remote-pairing.plist")
)

let tunnel = try await session.openCoreDeviceTunnel()
let network = try CoreDeviceUserspaceNetwork(tunnel: tunnel)
try await RemotePairingTrust.establishIfNeeded(
    for: identity,
    using: network,
    discoveryPort: network.configuration.serviceDiscoveryPort
)

let services = try await client.connect(
    toRemoteServicesUsing: network,
    discoveryPort: network.configuration.serviceDiscoveryPort
)
try await services.launchApplication(
    bundleIdentifier: "com.example.app",
    options: ApplicationLaunchOptions(terminateExistingProcess: true)
)
```

`CoreDeviceUserspaceNetwork` is a `DeviceTransport`, so a `DeviceSession`
opened through it works like one opened over usbmux. To let other tools use
the tunnel too, start a gateway on it:

```swift
let gateway = try await CoreDeviceUserspaceGateway.start(network: network)
defer { gateway.close() }
print("Gateway:", "\(gateway.host):\(gateway.port)")
```

Clients of the gateway open a TCP connection and send a 20-byte header first.
It holds the device's 16-byte IPv6 address and then the service port as a
little-endian 32-bit integer.

### Direct remote-pairing tunnels

`RemotePairingTunnel` is a second route, for apps that already reach the
device's remote-pairing endpoint over the network and run their own packet
interface. It verifies an accepted identity, negotiates the tunnel and hands
back the network settings:

```swift
guard RemotePairingTunnel.isSupported else {
    throw RorkDeviceError.secureSessionUnsupported
}

let tunnel = try await RemotePairingTunnel.connect(
    to: "10.7.0.1",
    using: identity
)
defer { tunnel.close() }

let configuration = tunnel.configuration
print(configuration.hostAddress, configuration.deviceAddress)
print(configuration.maximumTransmissionUnit)
```

The app moves IPv6 packets between its interface and the tunnel with
`sendPacket(_:)` and `receivePacket()`. Once the route to `deviceAddress` is
up, connect to RSD:

```swift
let services = try await DeviceClient().connect(
    toRemoteServicesAt: configuration.deviceAddress,
    port: configuration.serviceDiscoveryPort
)
let applications = try await services.installedApplications()
```

Keep the tunnel open for as long as you use any service. On Apple platforms,
`connect(to:port:using:through:requestedMaximumTransmissionUnit:timeout:)`
binds the connection to a specific `NWInterface` for Network Extension
providers. This route needs Apple's Network and Security frameworks, so
`isSupported` is false on Windows and Linux.
