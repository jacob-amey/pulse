# Distribution procedure

The provided 1.0.0 build 4 binaries are ad-hoc signed with hardened runtime.
Strict integrity checks pass. Gatekeeper distribution assessment rejects them;
no Developer ID or notarization claim is made. The exact tested executable hash
is `fea38362076657f9677ba3c3009d7d8a9db012086af89d28320de98648a91fd7`.

## Reproduce local packages

Run `./script/test.sh`, `./script/package.sh`, `./script/verify.sh`, then
`./script/export_source.sh`. `package.sh` rebuilds and ad-hoc signs the app.
Build outputs belong in outputs/, never the Git source tree. A rebuild may differ
from the verified binary; test its actual packaged, independent launch.

## Developer ID release

Required: your Developer ID Application certificate and private key in the
keychain; a valid notarytool keychain profile with Apple authorization. An Apple
Development identity is not a distribution identity. No credentials are bundled.

Build/package first. Update the installation/release wording to match the
intended signed release, and keep equivalent installation guidance in the DMG
stage's READ ME FIRST.md before signing. From the repository root:

```sh
PULSE_DEVELOPER_ID='Developer ID Application: Your Name (TEAMID)' \
PULSE_NOTARY_PROFILE='YourNotaryProfile' ./script/sign_and_notarize.sh
```

The existing script signs/verifies the app, submits it to Apple's notary service,
staples/validates it, repackages the stapled app, signs/notarizes/staples the DMG,
and refreshes package checksums. This procedure is prepared but unexecuted with
Developer ID credentials. There is no nested helper/framework in this bundle.

After signing, run verify.sh, validate staple and Gatekeeper assessment for both
app and DMG, and test the distributed copy under quarantine on another Mac/fresh
user. Update signing/test status only with recorded results. Regenerate the
source archive and all checksums, then replace the release folder's assets and
manifests. Do not rerun package.sh afterward: it replaces the app with an ad-hoc
rebuild. Final signed bytes must be the bytes uploaded.

Keep a GitHub release draft until its assets and claims are reviewed. The current
ad-hoc binaries should remain explicitly labeled local preview/prerelease.
Do not publish them as a notarized or broadly tested stable distribution.
