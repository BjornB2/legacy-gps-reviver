# Release packaging

This document describes the manual release pipeline in
[release.yml](../.github/workflows/release.yml). It prepares downloadable apps so
users do not need Python, Java, Osmium, Homebrew or a source checkout. It is a
pipeline contract, not evidence that a downloadable release has been published.
A public download link should appear only after a validated release asset exists.

## Build and publication are separate

The **Release packages** workflow has no push or tag trigger. Start it manually
with a version such as `0.1.0` or `0.1.0-beta.1`. Its defaults are:

- `prerelease`: true.
- `sign_and_notarize`: false.
- `allow_unsigned`: true (the maintainer’s chosen distribution mode).
- `publish`: false.

The native jobs run tests on `macos-26` (arm64) and `macos-26-intel` (x86_64).
Each builds its own portable app, then uploads a ZIP that preserves executable
permissions and symlinks. An arm64 job combines both apps, validates the
Universal 2 package, and retains the validated files as Actions artifacts.
No device connection or live map download is required for the tests.

An ad-hoc-signed build may be published only when `allow_unsigned` is explicitly
enabled, both architectures pass validation, and the complete corresponding-source
archive is ready. Turning off that option without enabling notarization retains
Actions artifacts but blocks public distribution.

When signing credentials are configured, select `sign_and_notarize`. Inspect a
non-publishing run first. Then run the same reviewed revision with `publish`
enabled. Publication requires all prior jobs to succeed and the assembly
manifest to report a valid, distributable package. The publishing job alone
receives `contents: write`. It creates a release tagged `v<version>` targeting
the workflow's exact commit, with the selected prerelease status. It does not
replace existing releases or upload unlisted build-directory files.

Before a public release, confirm the portable package works on clean Apple
Silicon and Intel Macs without development dependencies. The build jobs provide
native-host test coverage; they do not prove an interactive clean-install test,
on-device map transfer, or recovery after a disconnected cable.

## Script contract

Both scripts execute from the repository root and accept `--version <version>`.

```sh
./scripts/release.sh --arch arm64 --version 0.1.0 --output /tmp/native-release
./scripts/assemble-release.sh --version 0.1.0 \
  --arm64 '/tmp/arm64/Legacy GPS Reviver.app' \
  --x86_64 '/tmp/x86_64/Legacy GPS Reviver.app' \
  --output /tmp/universal-release
```

`release.sh` stages `Legacy GPS Reviver.app` directly inside its output
directory. All required runtime components must be in the app rather than
referencing the build checkout or the host's Homebrew installation. The app
must preserve dependency licenses and the required source-availability notices.

`assemble-release.sh` combines native executables and bundled runtimes,
performs package validation, optionally signs/notarizes, and writes its ZIP or
DMG packages directly inside its output directory. It must exit unsuccessfully
when a requested signing or notarization operation fails. An ad hoc signature
must never be treated as Developer ID signing.

The assembly output also contains `release-manifest.json`:

```json
{
  "version": "0.1.0",
  "architectures": ["arm64", "x86_64"],
  "distributable": false,
  "validation": {"valid": true},
  "artifacts": [
    {"name": "<package filename>.zip", "sha256": "<SHA-256>", "bytes": 123}
  ]
}
```

The example is structural; its filename, digest and size are placeholders.
`distributable` may be true only after functional and source validation plus
either successful notarization or explicitly enabled unsigned distribution.
Validation covers portable runtime/dependency
closure, supported executable architectures, app signatures, package contents
and notarization/stapling results where applicable. A manifest is a summary of
those checks, not a substitute for them.

The workflow independently checks the requested version, both architecture
names, `validation.valid`, nonempty artifact list, safe package basenames,
package existence, byte sizes and SHA-256 digests. Only those verified packages
and the manifest enter the final release artifact. Build artifacts expire after
7 days; assembled Actions artifacts after 14 days. Public GitHub Release assets
remain independently available after publication.

## Optional signing credentials

No signing secrets are needed for the default build-only workflow. To opt in,
configure these repository secrets through GitHub's settings:

| Secret | Content |
| --- | --- |
| `DEVELOPER_ID_CERTIFICATE_BASE64` | Base64-encoded Developer ID Application certificate/private key exported as a password-protected `.p12` |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Password for that `.p12` |
| `DEVELOPER_ID_IDENTITY` | Exact signing identity accepted by `codesign` |
| `APPLE_NOTARY_KEY_BASE64` | Base64-encoded App Store Connect notarization API private key (`.p8`) |
| `APPLE_NOTARY_KEY_ID` | API key ID |
| `APPLE_NOTARY_ISSUER_ID` | API issuer ID |

The opt-in step fails if any credential is missing. It imports the certificate
into a temporary keychain, writes the API key with restrictive permissions,
and passes these environment variables to the assembly script:

```text
REVIVER_SIGN_IDENTITY
REVIVER_NOTARY_KEY_FILE
REVIVER_NOTARY_KEY_ID
REVIVER_NOTARY_ISSUER
```

Temporary files and the keychain are removed in an always-run cleanup step.
Credentials are neither artifacts nor release assets. Keep private keys out of
the source tree and logs. Review the workflow and assembly script before giving
a revision access to these secrets.

## Before enabling public downloads

Review the assembled app and licenses, run the clean-machine checks, and confirm
that the generated manifest represents actual completed checks. Verify the
public release URL and its checksum before linking it from the website or
README. Retain the source-build instructions for contributors, while making the
verified release package the normal installation path for users.

## Current distribution choice

The maintainer explicitly chose releases without an Apple Developer membership.
Set `allow_unsigned=true` in the manual workflow (or `REVIVER_ALLOW_UNSIGNED=1`
for assembly). The app still has an ad-hoc integrity signature; it has no verified
Developer ID identity and is not notarized. This choice never skips functional,
architecture, relocation, checksums or corresponding-source gates.

Include the first-launch procedure in the release notes: after trying to open
from Applications, use **System Settings → Privacy & Security → Open Anyway**
and confirm the app. Follow [Apple's documented procedure](https://support.apple.com/en-us/102445).
Do not ask users to disable Gatekeeper globally or use a blanket quarantine-removal
command. Damaged or mismatched downloads should be checked against SHA256SUMS.
