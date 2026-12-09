# RorkDeviceWeb

`RorkDeviceWeb` lets a web app talk to an iPhone over WebUSB. It is the
Swift side of a WebAssembly build. It claims the device's USB interface,
speaks usbmux over it directly, and hands back the same `DeviceSession` the
native library uses. With it a web page can pair a device, open Lockdown
sessions, list apps, move files and install IPAs.

## Requirements

`RorkDeviceWeb` is a separate product that appears only when the package is
built with Swift 6.3 or newer:

```swift
.product(name: "RorkDeviceWeb", package: "rork-device")
```

It targets WASI through JavaScriptKit. The page that loads it must offer
WebUSB and Web Crypto. In native builds the module still compiles, but
`WebUSB.isSupported` is false.

## Pairing and opening a session

`WebUSB.requestDevice()` shows the browser's device picker, so call it from a
user action such as a button click.

```swift
import RorkDevice
import RorkDeviceWeb

guard WebUSB.isSupported else {
    throw WebUSBError.unavailable
}

let device = try await WebUSB.requestDevice()
let connection = try await device.connect()

do {
    let hostIdentifier = WebUSBHostIdentifier()
    let pairingRecord = try await connection.pair(using: hostIdentifier) { progress in
        if progress == .waitingForUserConfirmation {
            print("Tap Trust on the iPhone.")
        }
    }

    let session = try await connection.openSession(using: pairingRecord)
    let applications = try await session.installedApplications()
    print("Installed applications:", applications.count)
} catch {
    await connection.close()
    throw error
}
await connection.close()
```

Store `hostIdentifier` once per installation of your web app, and store each
`pairingRecord` for its device. On later visits, decode the same
`WebUSBHostIdentifier` and call `openSession(using:)` with the saved record
instead of pairing again. Records accepted for one host identifier may not
work with a new one.

## Things to know

The browser and native device software cannot use the iPhone's USB interface
at the same time. A device returned by `WebUSB.authorizedDevices()` can stay
unusable after another program has held the interface. Use
`authorizedDevices()` only for passive discovery or a first automatic
attempt. Have an explicit Connect or Retry button call `requestDevice()`
directly, so the browser hands over a fresh device.

Always call `close()` on the connection when you are done, including after
an error. It releases and resets the interface, so the operating system and
native tools can see the iPhone again.

Your web app owns everything around the connection. That includes the user
action, the permission UI, storage, progress display and when to reconnect.
