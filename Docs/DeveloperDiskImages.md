# Developer Disk Images

Launching apps, and the other developer services that CoreDevice offers,
need a personalized Developer Disk Image (DDI) mounted on the device. The
image comes from Xcode or another trusted source as a Restore directory that
holds a `BuildManifest.plist` and the image files. rork-device asks Apple's
signing server (TSS) for a ticket for the device when it needs one, and then
mounts the image.

## Commands

```sh
rorkdevice image list --json
rorkdevice image mount --path Restore --json
rorkdevice image auto --archive-url https://example.com/DDI.zip --sha256 HEX --json
rorkdevice image unmount
```

`image list` reports the mounted images by signature:

```json
{"count":1,"signatures":["070de37b..."]}
```

`image mount` mounts a Restore directory that is already on disk.
`image auto` downloads a ZIP archive over HTTPS, checks it against the
SHA-256 you pass, extracts it into a cache and mounts it. Pass the digest as
64 hexadecimal characters. The cache is `rork-device/DeveloperDiskImages` in
the user's caches directory. On macOS that is
`~/Library/Caches/rork-device/DeveloperDiskImages`. Use `--cache-directory`
to put it elsewhere.

The cache is keyed by the digest. If it already holds an extracted image for
that digest, `image auto` mounts it without downloading or checking the
archive again. Anyone who can write to the cache can change what gets
mounted, so keep it private.

Both commands print one JSON object with `--json`:

```json
{"status":"mounted","ticketSource":"appleTSS","requiresTunnelRestart":true}
```

`status` is `mounted` or `alreadyMounted`. `ticketSource` says where the
ticket came from. `deviceManifest` means the device reused a ticket it
already had, and `appleTSS` means Apple issued a new one. It is absent when
the image was already mounted.

When `requiresTunnelRestart` is true, start a new CoreDevice tunnel before
using developer services. Remote Service Discovery lists its services when
the tunnel opens, so a tunnel that was open before the mount does not see the
new ones.

All `image` commands need a Lockdown route, such as the default usbmux route
or `--udid`.

## Devices newer than the image

When the image's `BuildManifest.plist` has no entry for the device, for
example for an iPhone released after the image, rork-device installs the
image's Cryptex1 identity through cryptexd instead. That needs a Cryptex1
identity whose chip, type and product class match the values cryptexd reports
for the device. Without one, the command names the board or Cryptex1 values
the image does not support and installs nothing.

cryptexd is reachable only through Remote Service Discovery, so the command
opens a CoreDevice tunnel for the install and closes it afterwards. This
works alongside a tunnel that is already running for the device. The
Restore directory must hold each Cryptex1 file at the path its manifest entry
names, relative to the Restore directory. Those are the cryptex disk image and
its `.cryptex_info`, `.root_hash` and `.trustcache` files. A refusal from
cryptexd fails with the `cryptexd` [failure code](Failures.md).

## In Swift

```swift
let result = try await session.mountPersonalizedDeveloperDiskImage(
    from: URL(fileURLWithPath: "Restore", isDirectory: true)
)

let source = try DeveloperDiskImageSource(
    archiveURL: URL(string: "https://example.com/DDI.zip")!,
    expectedSHA256: expectedDigest
)
let downloaded = try await session.mountPersonalizedDeveloperDiskImage(from: source)

if downloaded.requiresTunnelRestart {
    // Open a new tunnel before using developer services.
}
```

`unmountPersonalizedDeveloperDiskImage()` and
`mountedPersonalizedDeveloperDiskImages()` match `image unmount` and
`image list`.
