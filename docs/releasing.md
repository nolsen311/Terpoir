<!-- SPDX-License-Identifier: GPL-3.0-or-later WITH AdditionRef-Terpoir-AppStore-exception -->
<!-- Copyright (C) 2026 The Terpoir Authors -->

# Releasing

How a release goes from a tag to a signed foss APK on GitHub and a signed
bundle on Google Play. GitHub offers only the foss APK (maintainer, 2026-10-13):
the Play build's text recognition comes from Google Play, so a Play APK
installed from GitHub can't have it. CI builds; only the maintainer signs, offline, with the
YubiKey (`docs/design-decisions.md`, "Signing keys"). Signing material
never reaches CI or the repository.

## One-time setup (maintainer's machine)

1. **Tools:**
   - `yubico-piv-tool`, which provides `libykcs11`, the YubiKey's PKCS#11
     module, and `ykman`;
   - the Android build-tools (`apksigner`, `zipalign`) on `PATH`;
   - a JDK 17 or newer (`jarsigner`, `keytool`);
   - `gh`, logged in.
2. **The app signing key's slot.** `ykman piv info` lists the slots that
   hold a key and certificate. The script uses slot `9a` unless
   `TERPOIR_APP_SLOT` says otherwise.
   - **PIN policy:** Java's PKCS#11 provider, which `apksigner` and
     `jarsigner` use, can't handle a key whose PIN policy is "always" (a
     PIN for every signature). That is slot `9c`'s default. If signing
     fails with `CKR_USER_NOT_LOGGED_IN`, the key needs PIN policy "once":
     re-import it from the offline backup with `--pin-policy ONCE`
     (keeping `--touch-policy ALWAYS`), into both YubiKeys.
3. **Pin the certificate.** Its SHA-256 fingerprint goes into
   `android/release/app-certificate.sha256` in a PR. From then on, the
   script refuses an APK signed by any other key:
   ```bash
   ykman piv certificates export 9a - | openssl x509 -noout -fingerprint -sha256
   ```
   The same certificate's SHA-1 (`-fingerprint -sha1`) goes into
   Terpoir-infra's `maps_release_sha1s`, for the release Google Maps key.
   The SHA-256 is also published in the README and on terpoir.app (Phase 4).
4. **The Play upload key** (only once the Play developer account exists).
   It signs the bundle uploaded to Play, and Google re-signs the app with
   the app signing key it holds (Play App Signing). Lower stakes than the
   app key: Google can reset a lost upload key. So generate it on the
   primary YubiKey itself, in a retired slot such as `82`:
   ```bash
   ykman piv keys generate --algorithm ECCP256 --pin-policy ONCE --touch-policy ALWAYS 82 upload.pub.pem
   ykman piv certificates generate --subject "CN=Terpoir upload key" --valid-days 10000 82 upload.pub.pem
   ykman piv certificates export 82 upload.pem   # for the Play Console
   ```
   Then set `TERPOIR_UPLOAD_SLOT=82` when signing. (Any slot works, as
   long as `TERPOIR_UPLOAD_SLOT` names it. The maintainer's upload key is
   in slot `9d`, so the commands below use that.)

## Checking the YubiKeys

`android/scripts/check-yubikeys.sh` checks the release YubiKeys without a
PIN: it uses no PIN attempt and changes nothing on them. Run it with one
key plugged in, then the other (or both at once). For each key it shows:

- the PIV PIN and PUK tries left, and the FIDO2 PIN tries left. The PIV
  PIN signs the APK and the bundle; the FIDO2 PIN signs the tag and
  `SHA256SUMS`. Below the maximum means a wrong PIN was entered since the
  last correct one. The PIV PIN locks after 3 wrong tries in a row and
  only the PUK unlocks it; if the PUK locks too, the only way back is a
  reset that erases the key's PIV keys. So after a failure, check here
  before trying again;
- each signing slot's key (algorithm, PIN and touch policy, imported or
  generated on the key) and certificate fingerprints;
- whether the app signing slot holds the pinned certificate, and whether
  the upload key slot holds a key at all. An upload key generated on a
  YubiKey exists only on that key: the other can't sign Play bundles.

It saves each key's slot details under `~/terpoir-releases/yubikey-check`
and compares every saved key with the others, so the two keys can be
checked one after the other.

## Google Play (one-time setup)

`android/scripts/play-upload.sh` sends the signed bundle to Google Play
through the Google Play Developer API. It runs on the maintainer's machine,
because the bundle is signed there; `release.sh` runs it as its last step.
There is no key file: the maintainer's own `gcloud` login asks Google's IAM
Credentials API for a 10-minute token of a Play publisher service account,
scoped to the Play Developer API.

1. **The app in the Play Console.** The API can't create an app or make its
   first release. Create the app, then upload the first signed bundle by
   hand (`~/terpoir-releases/terpoir-release-<version>/signed/`). That
   enrolls the app in Play App Signing and registers the upload key.
2. **The service account** (Terpoir-infra, `play.tf`): the Play
   publisher service account, and the Token Creator role on it for the
   maintainer's Google account (the `PLAY_RELEASE_MEMBERS` repository
   variable there). Enable the Google Play Android Developer API in the same
   project (Terpoir-infra BOOTSTRAP B7).
3. **Access in the Play Console:** Users and permissions > Invite new
   users, with the service account's email. Give it access to Terpoir only,
   with "Release apps to testing tracks" (add "Release to production" only
   if production releases should be automated too).
4. **On the maintainer's machine:**
   ```bash
   export TERPOIR_PLAY_SERVICE_ACCOUNT=terpoir-play-publisher@<project>.iam.gserviceaccount.com
   ```
   `gcloud auth login` as a Google account holding the Token Creator role
   on the service account (`gcloud auth list` shows which one is active).

**If Play answers 403 "The caller does not have permission"** while the
token step succeeds and the Play Console shows the service account with the
right permissions: remove the service account in Users and permissions and
invite it again with the same permissions, then wait 10–15 minutes. On
2026-10-22 a week-old invite with correct-looking grants was refused this
way until it was re-invited. To test access without uploading anything,
open and discard an edit:

```bash
TOKEN=$(curl -sS -X POST \
  -H "Authorization: Bearer $(gcloud auth print-access-token)" \
  -H "Content-Type: application/json" \
  -d '{"scope":["https://www.googleapis.com/auth/androidpublisher"],"lifetime":"600s"}' \
  "https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/$TERPOIR_PLAY_SERVICE_ACCOUNT:generateAccessToken" \
  | jq -r .accessToken)
EDIT=$(curl -sS -X POST -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" -d '{}' \
  "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/app.terpoir/edits" \
  | tee /dev/stderr | jq -r '.id // empty')
[ -n "$EDIT" ] && curl -sS -X DELETE -H "Authorization: Bearer $TOKEN" \
  "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/app.terpoir/edits/$EDIT" \
  && echo "access works; edit $EDIT discarded"
unset TOKEN
```

**Track and status:** by default the bundle goes to the **internal** track
as a **draft** release, which waits in the Play Console for "Start
rollout". A draft is also the only kind an app that hasn't been published
yet accepts. Later, `TERPOIR_PLAY_TRACK` (`alpha`, `beta`, `production`)
and `TERPOIR_PLAY_STATUS=completed` change both. The upload is one API
edit, committed only once every step succeeded, so a failure changes
nothing on Play. The R8 mapping goes with it, so Play's crash reports show
real names.

## Each release

**Shortcut:** once the version PR is merged, `android/scripts/release.sh
v0.1.0` does steps 2 to 6 below in one run. It asks before it tags and
pushes, signs the tag, waits for CI, runs `sign-release.sh --upload` (PIN
once, a touch per signature), asks before publishing on GitHub, asks
before opening the pull request that publishes the hashes on terpoir.app
(step 5), and asks before sending the bundle to Google Play. It is safe to
re-run after an interruption. Set `TERPOIR_UPLOAD_SLOT=9d` (the upload key's slot) in the
environment, as for `sign-release.sh`; without it the script asks before
going on, since the bundle then can't go to Play (0.10.0 was first signed
without it). `SHA256SUMS` is signed with git's `user.signingkey`, the
tag's key, unless `TERPOIR_SSH_KEY` names another; without either it asks
too, since `publish-hashes.sh` needs the signature. It writes
signed builds under `~/terpoir-releases` (`TERPOIR_WORK_DIR`). Nothing is
signed in CI: it only chains the steps by hand.

On the maintainer's machine, run it with the SSH agent switched off:

```bash
SSH_AUTH_SOCK= TERPOIR_UPLOAD_SLOT=9d android/scripts/release.sh v0.2.0
```

The tag and `SHA256SUMS` are signed with the YubiKey's `ed25519-sk` SSH
key. With `SSH_AUTH_SOCK` set, `git tag -s` and `ssh-keygen -Y sign` go
through the desktop's SSH agent, which can't use a security-key key.
Empty, they use the YubiKey directly (touch it when it blinks). The
fetches use HTTPS, so nothing else needs the agent.

The steps, for doing them separately:

1. **Version:** a PR raises `versionCode` and sets `versionName` in
   `android/app/build.gradle.kts`, and adds the version's release notes and
   its **Headline:** and **Summary:** lines to `docs/play-listing.md` (the
   release image uses the headline, the Mastodon post the summary), with
   the same notes in
   `fastlane/metadata/android/en-US/changelogs/<versionCode>.txt` for
   F-Droid. Merge it.
2. **Tag** that commit on `main`, signed with the YubiKey's SSH key, and
   push the tag:
   ```bash
   git tag -s v0.1.0 -m "Terpoir 0.1.0"
   git push origin v0.1.0
   ```
3. **CI** (`.github/workflows/release.yml`):
   - checks the tag is on `main` and matches `versionName`, and that
     `docs/play-listing.md` has the version's release notes, headline and
     summary, that F-Droid's changelog file holds the same notes, and that
     its Mastodon post fits;
   - builds the unsigned foss APK and Play bundle (the Rust core and the
     OCR libraries from source, reproducibly), and runs every check;
   - writes CycloneDX SBOMs of the foss and Play builds, the Rust core (per
     Android target) and the OCR libraries' sources, with
     `SBOM-SHA256SUMS` (`.github/scripts/release-sboms.sh`);
   - creates a draft release holding them and `UNSIGNED-SHA256SUMS`, its
     page opening with the release notes under "What's new".

   The build runs in the `release` environment, which holds the release
   Google Maps key once Terpoir-infra provides it. Without the key, the
   Play build doesn't offer Google Maps.
4. **Sign** with the YubiKey plugged in (one PIN entry, a touch per
   signature):
   ```bash
   TERPOIR_UPLOAD_SLOT=9d android/scripts/sign-release.sh v0.1.0 --upload
   ```
   The script:
   - downloads the unsigned builds and checks them against CI's hashes;
   - signs the foss APK with the app key and the bundle with the upload key;
   - verifies every signature and the pinned certificate;
   - writes `SHA256SUMS`, and signs it if `TERPOIR_SSH_KEY` names an
     `ed25519-sk` key;
   - with `--upload`, replaces the unsigned files on the draft with the
     signed APK and `SHA256SUMS`.

   The signed bundle stays local.
5. **Publish:** check the draft, then publish it (this also posts it to
   Mastodon, `announce.yml`):
   ```bash
   gh release edit v0.1.0 --draft=false
   ```
   Then publish its signed hashes on terpoir.app/releases/: this checks
   `SHA256SUMS.sig` against `android/release/allowed_signers`, copies the
   files to `site/releases/v0.1.0/`, regenerates the page, and opens a pull
   request from a temporary worktree with your sign-off. The site deploys
   when it merges.
   ```bash
   android/scripts/publish-hashes.sh --pr v0.1.0
   ```
6. **Google Play** (see the one-time setup above):
   ```bash
   android/scripts/play-upload.sh v0.1.0
   ```
   Then start the rollout in the Play Console, while releases are drafts.
   **F-Droid** needs nothing: once the app is in `fdroiddata`, F-Droid's
   bot picks up the tag, builds it, and publishes the signed APK when its
   build matches, usually within a few days (`android/fdroid/README.md`,
   "Each release"). If it doesn't appear, check F-Droid's build status.
7. **Compatibility fixtures:** generate a database, an export and sync
   blobs with the new tag's own code (in a separate checkout with its own
   `CARGO_TARGET_DIR`) and check them in under
   `core/crates/terpoir-ffi/tests/fixtures/<version>/` in a PR, as that
   directory's `README.md` describes. `cargo test` then checks that every
   later version still opens them. Not done by `release.sh`.

## iOS (TestFlight)

`.github/workflows/ios-release.yml` runs on the same `v*` tags. It builds
for TestFlight only when the tag's version is iOS's `MARKETING_VERSION` in
`ios/project.yml`; for any other tag it builds nothing.

1. Bump `MARKETING_VERSION` in `ios/project.yml` in the version PR when the
   release includes iOS. The build number is the workflow's run number.
   `project.yml` sets `CFBundleShortVersionString` and `CFBundleVersion`
   from those two (XcodeGen otherwise writes "1.0" and "1"), and the
   archive step stops if the app doesn't carry the tag's version and the
   run number. Builds up to v0.11.0 were all "1.0 (1)" for that reason.
2. Push the tag as for Android. The `build` job archives the app unsigned
   and holds no secrets.
3. Approve the `testflight` job (the `app-store` environment). It signs
   with the distribution certificate and profile, and uploads to
   TestFlight with the App Store Connect key, which can upload but not
   submit.
4. In App Store Connect, answer the build's export compliance questions,
   then add it to internal testing. Submitting for review stays manual.

The certificate, its password, the two profiles and the API key are
secrets of the `app-store` environment only (`docs/design-decisions.md`,
"Signing keys"). The certificate and profiles expire after a year: make
new ones as in the first setup and replace the secrets.

**App Store screenshots** (when the screens change): in GitHub, Actions →
iOS → Run workflow on `main`, with "Draw the App Store screenshots" on.
The run's `ios-store-screenshots` artifact holds five PNGs from the real
screens over a demo journal (`ios/StoreScreenshots`), at the largest
iPhone's size; upload them in App Store Connect under the version's
iPhone screenshots.

**The widget extension's profile** (quick capture, from 0.12; once):
1. In the Apple Developer portal, under Identifiers, register an App ID
   `app.terpoir.widgets` (no capabilities needed).
2. Under Profiles, create an App Store Connect distribution profile for
   it with the existing distribution certificate, and download it.
3. Add it to the `app-store` environment as `APPLE_WIDGETS_PROFILE_BASE64`
   (`base64 -i profile.mobileprovision | pbcopy` on a Mac, or
   `base64 -w0 profile.mobileprovision` on Linux).

Without it, the `testflight` job stops at "Check the secrets" and names it.

## Notes

- **Crash stack traces:** release builds are shrunk and obfuscated by R8,
  so their stack traces show renamed classes. Each release keeps R8's
  mappings (`terpoir-foss-<version>-mapping.txt`, and the Play one) as
  release assets; `play-upload.sh` also gives Play its mapping. Decode a trace with the Android build-tools' `retrace`:
  `retrace terpoir-foss-<version>-mapping.txt trace.txt`.
- **SBOMs:** the `.cdx.json` assets and `SBOM-SHA256SUMS` stay on the
  release as CI made them; `sign-release.sh` doesn't touch them, and the
  signed `SHA256SUMS` lists only the APK, so `sha256sum -c SHA256SUMS`
  works with the APK alone.

- **Signature schemes:** minSdk is 30, so `apksigner` signs with APK
  Signature Scheme v3 only. v1/v2 aren't needed, and v4 (`.idsig` files,
  for incremental installs) is turned off. All three are turned off
  explicitly: left to its defaults, `apksigner` 37 still wrote v1 (JAR)
  files into 0.9.0, which F-Droid's signature copy doesn't reproduce.
- **Signature only:** the signed APK is CI's unsigned APK plus the
  signature, so F-Droid can check its own build against it.
  `--alignment-preserved` keeps the build's own entry alignment (by
  default `apksigner` re-aligns entries, as it did for 0.9.0), and the
  script stops if the signed APK's entries differ in any byte from the
  unsigned build's.
- **Tested:** the script was run end to end against SoftHSM, a software
  PKCS#11 token holding keys under the YubiKey's slot labels: signing,
  verification, and refusing a certificate that doesn't match the pin.
  It has not yet run against a YubiKey.
