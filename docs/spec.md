# Freedom Terminal Homebrew tap: specification

Status: draft, Nov 29, 2026. Owner decision: one tap for the whole brand, named `freedom-terminal/tap`.

## Why

Two Mac apps ship as a direct download: Gamendori and Koegaki. Gamendori has its own tap (`vishutdhar/gamendori`). Koegaki has none. The owner wants one standard for every app, not one method per app.

## What the tap must do

1. A person installs any direct-download Freedom Terminal Mac app with one command form:
   `brew install --cask freedom-terminal/tap/<app>`
2. The tap holds one cask per direct-download Mac app. Today: `gamendori`, `koegaki`.
3. Each cask installs the same disk image that the app's Sparkle appcast names. The tap publishes no binaries of its own.
4. Each cask follows the app's appcast for new versions (`livecheck` with the Sparkle strategy) and declares `auto_updates true`, because the app updates itself.
5. A new app release reaches the tap without a hand edit: a scheduled run reads each appcast, and when a cask is behind it opens a pull request with the new version and checksum. A person or the app's release session reviews and merges that pull request. Nothing merges by itself.
6. Every pull request runs the Homebrew style and audit checks for every cask.

## What the tap does not do

1. It does not cover App Store, iPhone or Android apps. A cask cannot install them.
2. It does not replace Sparkle. In-app updates stay the main update path.
3. It does not store disk images, and it does not change where release files live.

## Scope of the first change

1. `Casks/gamendori.rb`: carried over from `vishutdhar/homebrew-gamendori` (version `1.7,10` there, `1.7` here under rule 1), checked against the live appcast and disk image.
2. `Casks/koegaki.rb`: new. Source of truth is `https://koegaki.com/appcast.xml`. The cask ships the default channel version (rule 9): 1.13.11 on Nov 29, 2026, the version koegaki.com links; 1.13.12 and 1.13.13 are on the `canary` channel. The disk image lives on GitHub Releases in `vishutdhar/koegaki-releases`. Minimum macOS is 14.0.
3. `README.md`: what the tap is, the install commands, the one-time trust step Homebrew 7 asks for, how updates work, support contact `support@freedom-terminal.com`, and "A Freedom Terminal product" with a link to https://freedom-terminal.com.
4. `.github/workflows/tests.yml`: style and audit for all casks on every pull request and on pushes to main.
5. `.github/workflows/bump.yml`: daily and on demand; compares each cask with its appcast; opens one pull request per cask that is behind.
6. `tasks/lessons.md`: the per-repository lessons file.

## Rules for every cask

1. `version` is the Sparkle short version. Use the pair `short,build` only when the download URL needs the build number; the strict audit rejects an unneeded build number.
2. `sha256` is the real checksum of the file at `url`. Never `:no_check`.
3. `url` must be the exact URL in the appcast enclosure for that version, or a pattern that produces it.
4. `depends_on macos:` matches the app's minimum system version.
5. `app` names the bundle exactly as it is inside the disk image.
6. `zap` lists only files that belong to the direct-download build of that app, found on a real install. It must never match another app, the App Store build of the same app (for Koegaki: `com.vishutdhar.koegaki.mac.appstore`), or test leftovers. No broad globs.
7. `uninstall quit:` names the app's bundle id so an uninstall closes the app first.
8. Koegaki: its login item and any launch agent it registers are named in `uninstall` only if they exist in the shipped build; verify, do not assume.
9. A cask ships only the default update channel. Appcast items that carry a `sparkle:channel` (for example Koegaki's `canary`) are skipped by the cask and by the version check, so the tap never widens a staged rollout. A promotion (channel tag removed) is what opens the version pull request.

## Rules for all text in the repository

1. No mention of any AI tool or model anywhere.
2. No em dashes and no emojis.
3. The only contact address is support@freedom-terminal.com.

## Migration of the old Gamendori tap (later change, not this one)

1. `vishutdhar/homebrew-gamendori` stays live so existing installs keep working.
2. After the new tap is public, its cask gets a notice that points to `freedom-terminal/tap/gamendori`, and the Gamendori site download page and its verify script change to the new command. That edit belongs to the Gamendori session.
3. The old tap retires only after the notice has been live for a full release cycle.

## Publishing (blocked on one owner step)

The GitHub organization `freedom-terminal` does not exist yet. Creating it needs the owner's GitHub sign-in in a browser. Until then the repository lives only on this Mac. After the organization exists: create the public repository `freedom-terminal/homebrew-tap`, push, open the first pull request, run the local review rounds, merge.

## How to verify

1. `brew style` and `brew audit --cask --strict` pass for both casks from a local tap.
2. `brew livecheck` reports the current appcast version for both casks.
3. The checksum in each cask equals `shasum -a 256` of the downloaded disk image.
4. `brew fetch --cask` from the local tap downloads each disk image and checks it against the cask checksum. A read-only mount of each image shows the expected app bundle name, bundle id, version and minimum system version; unmount it after. Never install a cask on this Mac, not even into a scratch `--appdir`: a second launchable copy breaks the one-copy rule, and the owner's installed copies in `/Applications` and `~/Applications` are never touched.
5. The bump workflow, run locally against a cask with a lowered version, produces the correct version and checksum.
6. `brew ruby tests/cask_rules_test.rb <tap>` passes: each cask's livecheck block reports the default item from an appcast fixture with a canary item above it (rule 9), and every uninstall and zap entry is an exact string with no glob character that matches no `.appstore` path (rule 6).

## Free-tier note

GitHub Actions minutes are free for public repositories. The bump run is one short job per day.
