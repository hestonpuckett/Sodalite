# Sodalite with full FEL (dual-layer) — your build steps

Prepared 2026-12-14. This copy of the Sodalite repo already contains the two
code changes and the build workflow. What's in it:

1. `project.yml` — `DualLayerDolbyVision` added to the AetherEngine package
   traits (line 58). This compiles in the full dual-layer FEL composer.
2. `Sodalite/Player/PlayerViewModel.swift` — `preferDualLayerDolbyVision: true`
   added to the video LoadOptions, so Profile 7 FEL sources take the
   dual-layer route instead of the 8.1 curve fold.
3. `.github/workflows/build-fel-tvos-ipa.yml` — a GitHub Actions workflow that
   builds an unsigned tvOS IPA on a macOS runner (no Mac needed) and uploads
   it as a downloadable artifact.

## What you do

1. **Fork** https://github.com/superuser404notfound/Sodalite into your own
   GitHub account (Fork button, top right).
2. **Copy the three changed files into your fork.** Easiest in the GitHub web
   UI, editing each file with the pencil icon:
   - `project.yml`: in the traits list (search for `DolbyVisionFelCurves`),
     add `, DualLayerDolbyVision` before the closing `]`.
   - `Sodalite/Player/PlayerViewModel.swift`: search for
     `forceDolbyVisionOnNonDVDisplay: preferences.forceDolbyVisionOnNonDVDisplay,`
     and add a new line under it: `preferDualLayerDolbyVision: true,`
   - `.github/workflows/build-fel-tvos-ipa.yml`: create this new file
     (Add file → Create new file, type the path including the folders) and
     paste in the contents from this prepared copy.
   Each save ("Commit changes") is one commit.
3. **Run the build.** In your fork: Actions tab → "Build FEL tvOS IPA
   (unsigned)" → Run workflow. (It also runs automatically after the
   workflow-file commit.) A build takes roughly 10–20 minutes.
4. **Download the IPA.** Open the finished run → Artifacts →
   `Sodalite-FEL-tvOS-ipa` (a zip containing `Sodalite-FEL-tvOS.ipa`).
5. **Sign and install with FlareStore** on your iPhone:
   - Pair the Apple TV (FlareStore: Settings → Devices → Apple TV; on the TV:
     Settings → Remotes and Devices → Remote Apps and Devices), install the
     VPN profile it offers.
   - Import your Apple TV certificate (Settings → Certificates → Add
     Certificate; P12 + mobileprovision, password `flarestore`) if it isn't
     already there.
   - Import the IPA, tap Edit, make sure it's signed with the **Apple TV**
     certificate, then install to the TV.

## Notes

- The FEL dual-layer route plays Profile 7 through the engine's own
  composer (software host), not AVPlayer. MEL titles are unaffected
  (lossless either way). Everything else behaves like the App Store build.
- Your fork stays yours: to pick up future upstream Sodalite updates, use
  GitHub's "Sync fork" button, then re-run the workflow. The two edits are
  small; if an upstream change ever conflicts with them, the sync will say
  so rather than silently dropping them.
- Certificate validity is whatever your FlareStore plan says (up to a year);
  if a cert is ever revoked, re-sign the same IPA with the replacement cert.
