# Security policy

## Supported versions

Security fixes apply to the latest commit on the `main` branch and the current macOS 14.0+ release build.

## Reporting a vulnerability

Report suspected vulnerabilities through [GitHub private vulnerability reporting](https://github.com/AlexAmes123/cropmark/security/advisories/new). Do not open a public GitHub issue for an unpatched security problem.

Include steps to reproduce the issue, affected macOS and Swift versions, and any proof-of-concept input file.

## Local security model

Cropmark runs locally on macOS with zero third-party packages and zero network requests.

- **Screen recording access.** Cropmark requests macOS Screen Recording permission only when you start a capture and never transmits captured pixels off the machine.
- **Pixel redaction.** Pixelate and Gaussian blur redaction alter the underlying image pixels during rendering and write the altered bitmap into exported PNG, JPEG, and clipboard outputs.
- **Temporary drag files.** Drag-out exports write PNG files to the user temporary directory (`cropmark-drag`) and prune files older than one hour on subsequent drags.
- **Code signing.** `scripts/build-app.sh` ad-hoc signs local builds (`codesign --force --deep --sign -`). Local builds are not notarized by Apple.
