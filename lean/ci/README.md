# Warper macOS release

Warper ships for macOS on Apple silicon only. Releases are built, packaged and uploaded from
ragmini; the `Lean release` workflow is disabled (no GitHub Actions) and only kept as a record of
the same steps.

1. Build: `lean/build.sh` builds `warp-oss` with `--no-default-features`, an explicit terminal
   feature list and the `lean` Cargo profile exactly as defined in `Cargo.toml`: no LTO, its
   default codegen units, no debug symbols, and stripped symbols. It prints the binary path.
2. Package with the Developer ID Application identity of the Apple Developer account
   `apple@ragokan.com` (team `D676V23HQA`). Pin it by SHA-1, because ragmini's keychain also
   holds Apple Development identities for the same team:

   ```bash
   GIT_RELEASE_TAG=lean-vX.Y.Z \
     WARPER_SIGNING_IDENTITY=E943A6C36D27AD5D2C4D88DD34FB1C0A06EE9208 \
     bash lean/ci/bundle-macos.sh target/lean/warp-oss dist/lean-vX.Y.Z
   ```

   Releases are not notarized: Warper is installed only on the publisher's own Macs, through the
   updater or over SSH, and neither marks the download for Gatekeeper. A copy downloaded with a
   browser is blocked until it is allowed under Privacy & Security. To notarize, also set
   `WARPER_NOTARY_PROFILE` to a profile stored with
   `xcrun notarytool store-credentials <profile> --apple-id apple@ragokan.com --team-id D676V23HQA`.
   Keep the same Apple team and `dev.warp.WarpOss` code identifier for updates. The tag accepts an
   optional nonempty `-prerelease` or `+build` suffix. Set it only for packaging; it supplies
   the plist and bundled `version.json`. The script writes `warper-macos-arm64.zip`,
   `warper-macos-arm64.dmg`, and `SHA256SUMS` after the signature checks.
3. Publish: push `lean`, push an annotated `lean-vX.Y.Z` tag, then
   `gh release create lean-vX.Y.Z --repo ragokan/warper --verify-tag --title lean-vX.Y.Z
   --notes-file <notes> dist/lean-vX.Y.Z/warper-macos-arm64.zip dist/lean-vX.Y.Z/warper-macos-arm64.dmg dist/lean-vX.Y.Z/SHA256SUMS`.
   Check that `gh run list --repo ragokan/warper` shows no new run.

Release packaging signs the Dock plug-in and the outer app with hardened runtime and secure
timestamps, and checks the extracted ZIP. With a notary profile it also notarizes the app and
DMG and staples their tickets.
The updater checks the archive checksum, bundle identifier, Developer ID signature, and
the installed signing team when available. Packaging also checks the bundle with
`verify-bundle.py` (plist, URL scheme, document types, usage descriptions, terminal services,
authorized client, arm64 Mach-O header, Cow icon, Dock tile plug-in, resources, settings schema,
licenses, the bundled `warper-update`, no `Resources/bin` CLI entry point, and `strings -a` finding
no embedded `lean-ci` or `lean-v<digit>` marker), then extracts the zip into a fresh directory and
checks it again. `codesign -dv --verbose=4` is printed. Packaging checks do not establish
successful GUI startup.

Do not launch a packaged candidate with only `HOME` overridden to isolate it. On macOS a bundled
app resolves its database and preferences from the real home and defaults domain, so such a run
shares the installed app's session database and can rewrite its window layout and defaults.
Check a candidate in a separate macOS user account or on another Mac.

The Oz and skill documentation under `resources/bundled/skills` is inert in the lean build. It
remains bundled with the other resources; verification requires the `bundled/` directory.

Workflows introduced by a future upstream sync can arrive enabled. After each sync, list all
workflows and disable every enabled one:

```bash
gh workflow list --all --repo ragokan/warper
gh workflow disable <workflow-id> --repo ragokan/warper
```

## Installing a release

Extract `warper-macos-arm64.zip`, or mount the DMG, and move `Warper.app` to Applications.
The first Developer ID release may ask again for a Files & Folders grant made on an older
ad-hoc build. Verify continuity by granting Desktop access to a shell in one signed version,
updating through Warper, and repeating the command in the next version. Also run
`codesign --verify --deep --strict` after launch and after changing the Dock icon.

For local packaging, omit `GIT_RELEASE_TAG`:

```bash
bash lean/ci/bundle-macos.sh target/lean/warp-oss dist
```

This signs ad hoc by default. Set `WARPER_SIGNING_IDENTITY` to the same Apple Development
identity for each local build if you want to test a stable local identity. Local artifacts are
not notarized. See [Apple's Gatekeeper instructions](https://support.apple.com/en-us/102445)
for older ad-hoc downloads.

## Local packaging checks

```bash
for script in lean/ci/bundle-macos.sh lean/warper-update; do bash -n "$script"; done
python3 -m unittest discover -s lean/ci -p '*_tests.py'
python3 lean/ci/verify-bundle.py /path/to/Warper.app
```
