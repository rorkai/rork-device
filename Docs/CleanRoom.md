# Clean-room development

rorkdevice talks to iPhones and iPads over usbmux, lockdown, RemoteXPC and the Apple services built on them. It is developed clean room, which means that how a device or a service behaves is learned by watching it and from published documentation, not from another implementation of the same protocols. This page lists the sources that rule allows, the ones it rules out, and how a pull request shows where a behavior came from.

## Sources you can use

- rorkdevice's own runs against a device, usbmuxd or Apple Mobile Device Service, including the replies, error codes and logs they produce.
- Traffic captured while rorkdevice talks to a device, on the usbmux socket, the network or a tunnel.
- Another tool run as a black box against the same device, as long as you don't read its code. Run it and rorkdevice against the same iPhone and compare the replies or the captured traffic.
- Apple's documentation.
- Microsoft's documentation, for the meaning of Win32 error codes that Apple Mobile Device Service returns on Windows.
- Public bug reports and forum posts that describe what a device or service did, as long as they don't quote another implementation's code.

## What is off limits

Don't open, read, port or translate another implementation of these protocols, in any language, Swift included. That covers projects such as libimobiledevice, usbmuxd and pymobiledevice3, and any other library or tool that speaks to these services. It also covers summaries of that code, so don't ask a code-wiki, code-search or similar service to explain how another project handles a message. When a bug report or forum post quotes such code, skip the quote.

## Recording research in a pull request

A reviewer should be able to see where each new or changed behavior came from. For a behavior you observed, give the command you ran, the device model and OS version, and the reply, error or log lines it produced. For a documented behavior, link the page. This usually belongs under Solution or Verification, and a commit body can carry the same note.

Before a command, a reply, a capture or a log excerpt goes into a pull request or a test fixture, remove pairing records, private keys, certificates and other credentials from it, and replace UDIDs, ECIDs, serial numbers and other device identifiers with made-up values. When the sources leave a behavior unexplained, say so under Notes rather than guessing.

## Third-party code

Code from other projects that rorkdevice ships is listed with its license in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
