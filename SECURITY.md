# Security policy

## Reporting a vulnerability

Report suspected vulnerabilities privately through this repository's
**Security → Report a vulnerability** form. Do not open a public issue or
pull request with the details.

Include the rork-device version, the host OS, the device model and iOS
version, what an attacker could do, and the smallest reproduction you can
share. We will confirm that we received the report, look into it, and agree
on disclosure with you. Test only against devices and computers you own.

## What to keep in mind

rork-device acts with the trust a device has given the computer it runs on.
These are the parts that need care.

- **Pairing records are credentials.** Anyone who holds a device's pairing
  record can open Lockdown sessions with that device. `rorkdevice pairing
  export` writes the record with your default file permissions, so store the
  file somewhere only you can read. The copies rorkdevice keeps in its
  `pairing-records` directory are readable by the owner only.
- **Remote-pairing identities are credentials too.** The identity file holds
  a private key that the device trusts for CoreDevice. rork-device creates it
  readable by the owner only. Keep it that way.
- **The tunnel gateway has no authentication.** While a tunnel runs, any
  process that can reach the gateway port can reach the device's services. It
  listens on `127.0.0.1` by default. Do not bind it to an address other
  computers can reach unless you add your own access control.
- **Serving mode trusts its standard input.** `tunnel start --serve` runs
  device commands for whatever writes to its standard input. Only the
  supervising process should hold that pipe.
- **Disk images are checked before use.** `image auto` downloads only over
  HTTPS, refuses redirects to plain HTTP, and checks the archive against the
  SHA-256 you pass before it extracts anything. Choose the source and the
  digest yourself. That check covers downloads only. A cached image for the
  same digest is mounted without checking it again, so keep the cache
  directory writable only by you.
