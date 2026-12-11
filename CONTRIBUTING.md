# Contributing

Thanks for helping. Bug reports, fixes and new device services are all
welcome.

## Before you start

rork-device is a clean-room implementation. That rule decides which sources
you may learn from, and it applies to every change, however small. Read
[Docs/CleanRoom.md](Docs/CleanRoom.md) before you write code or tests for a
device protocol. If you work with a coding agent, point it at
[AGENTS.md](AGENTS.md). It holds the same rules and the conventions for public
text.

## Reporting a bug

Open an issue with:

- the output of `rorkdevice --version`, or the package version you use,
- the host OS, and the device model and iOS version,
- the command or code you ran, and what it printed,
- the output with `RORKDEVICE_FAILURE_FORMAT=json` set, if the command failed.

Leave out UDIDs, pairing records, identity files and anything else that
identifies your device, unless they are the problem.

Report security problems privately instead. See [SECURITY.md](SECURITY.md).

## Sending a change

1. Build and test as described in [Docs/Development.md](Docs/Development.md).
   Add tests that run without a device, using the fake peers in `Tests`.
2. Keep each pull request to one change. Write commit messages as
   `type(scope): summary`, such as `fix(afc): close the file after a failed
   read`, with a body that says why.
3. Update the docs in `Docs/` when you change a command, an output format or
   a public API.
4. Describe the pull request as the
   [template](.github/pull_request_template.md) shows. Open with a one- or
   two-sentence summary, then the headings Problem, Solution, Verification
   and an optional Notes, in at most 200 words. Under Verification, say where
   you checked the change and what it showed.

By contributing, you agree that your work is licensed under the
[Apache License 2.0](LICENSE).
