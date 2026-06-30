# Release Guide

This project currently ships an ad-hoc signed, locally buildable macOS app bundle. It is not notarized unless you add your own Apple Developer signing and notarization workflow.

## Local Release

1. Update `CFBundleShortVersionString` and `CFBundleVersion` in `Resources/Info.plist`.
2. Update `CHANGELOG.md`.
3. Build and package:

```bash
./scripts/package_release.sh
```

4. Test the app from the generated zip:

```bash
open "Network Monitor.app"
```

5. Commit and push the version change.
6. Create and push a matching tag:

```bash
git tag v0.1.0
git push origin main --tags
```

The GitHub Actions workflow verifies that the tag matches the app version,
creates the GitHub Release, and uploads the zip from `dist/`.

`Resources/AppIcon.icns` is committed so release builds do not depend on
`iconutil`. Run `scripts/generate_icon.swift` manually when replacing the icon.

## GitHub Release Text

Use `docs/release-notes/v0.1.0.md` as the release notes for `v0.1.0`.

## Code Signing And Notarization

The default build script uses ad-hoc signing:

```bash
codesign --force --deep --sign - "Network Monitor.app"
```

For a polished public distribution, replace this with Developer ID signing and notarization.
