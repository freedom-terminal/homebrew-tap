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
5. A new app release reaches the tap without a hand edit: a run started every three hours reads each appcast, and when a cask is behind it opens a pull request with the new version and checksum, normally within about three hours of the release; a late or dropped start makes it later, and GitHub gives no upper bound. While a bump pull request for an older version of the same cask is open under the title Homebrew gives it (`<cask> <version>`), Homebrew opens none for the newer version: a person closes the older one without landing it, because its version no longer matches the feed and the audit on `main` would fail, and the next start opens the newer one. A person or the app's release session reviews and merges that pull request. Nothing merges by itself.
6. Every pull request runs the Homebrew style and audit checks for every cask.

## What the tap does not do

1. It does not cover App Store, iPhone or Android apps. A cask cannot install them.
2. It does not replace Sparkle. In-app updates stay the main update path.
3. It does not store disk images, and it does not change where release files live.

## Scope of the first change

1. `Casks/gamendori.rb`: carried over from `vishutdhar/homebrew-gamendori` (version `1.7,10` there, `1.7` here under rule 1), checked against the live appcast and disk image.
2. `Casks/koegaki.rb`: new. Source of truth is `https://koegaki.com/appcast.xml`. The cask ships the default channel version (rule 9): 1.13.11 on Nov 29, 2026, the version koegaki.com links; 1.13.12 and 1.13.13 are on the `canary` channel. The disk image lives on GitHub Releases in `vishutdhar/koegaki-releases`. Minimum macOS is 14.0.
3. `README.md`: what the tap is, the install commands, the one-time trust step Homebrew 7 asks for, how updates work, support contact `support@freedom-terminal.com`, and "A Freedom Terminal product" with a link to https://freedom-terminal.com.
4. `.github/workflows/tests.yml`: style and audit for all casks on every pull request and on pushes to main. The audit of every cask leaves out the feed version check, which runs only for the casks a change touches, so two releases on one day cannot turn each other's bump pull request red. It also runs the text rules check, the cask rules test and the script tests. `brew style` gets only the casks, the workflow files and the Markdown files, through `scripts/style-tap.sh`, and Homebrew's own configuration and command-line options decide what it inspects and which messages it ignores. Every file under `scripts/`, at any depth, must be a script named `.sh`, and each is checked by `bash -n` and by shellcheck at the version and sha256 pinned in `scripts/lint-scripts.sh`, run without rc files and without `SHELLCHECK_OPTS`, so a newer release of shellcheck, shfmt or Homebrew changes how the scripts are judged only through a reviewed change to that pin.
5. `.github/workflows/bump.yml`: every three hours at 41 minutes past, UTC, and on demand; compares each cask with its appcast; opens one pull request per cask that is behind. A second job, with no write access to contents or pull requests, starts the tests on each new bump pull request.
6. `tasks/lessons.md`: the per-repository lessons file.

## Rules for every cask

1. `version` is the Sparkle short version. Use the pair `short,build` only when the download URL needs the build number; the strict audit rejects an unneeded build number. A release always raises the short version: Homebrew compares short versions, so a higher build with a lower short version gets no bump pull request. A release never replaces the bytes at a published URL: a rebuild gets a new short version. If a rebuild does replace them, the livecheck version does not change, so no bump pull request opens and new installs fail the checksum. Recovery is a hand pull request with the new checksum.
2. `sha256` is the real checksum of the file at `url`. Never `:no_check`.
3. `url` must be the exact URL in the appcast enclosure for that version, or a pattern that produces it. The bump builds the new URL from the pattern. If a release renames the enclosure, the bump job fails loudly when the patterned URL serves nothing, and the enclosure check fails on the bump pull request, because the bump changed that cask. A person then fixes `url` by hand.
4. `depends_on macos:` matches the app's minimum system version.
5. `app` names the bundle exactly as it is inside the disk image, and it installs under that same name directly in the app folder, with no `target:` override, because the uninstall guard checks the app by that name.
6. `zap` lists only files that belong to the direct-download build of that app, found on a real install. It must never match another app, the App Store build of the same app (for Koegaki: `com.vishutdhar.koegaki.mac.appstore`), or test leftovers. No broad globs. Each zap path, after doubled and trailing slashes are removed, lies under `~/Library` and ends in the cask's own bundle id (or that id with `.plist` or `.savedState`) or its own product folder name, and none names a shared folder such as `~/Library/Application Support/FluidAudio`. Every `uninstall` and `zap` entry is an exact string: no glob character and nothing that could match a path containing `.appstore`, because the App Store build id begins with the direct build id.
   Evidence for the folders named after the product, checked Nov 29, 2026: the App Store builds are sandboxed. `GamendoriStore.entitlements` in the Gamendori repository sets `com.apple.security.app-sandbox` with no temporary file exceptions, and the built Koegaki App Store app (`com.vishutdhar.koegaki.mac.appstore`) carries `com.apple.security.app-sandbox`. A sandboxed app's Application Support folder lies inside its container, and both containers exist on this Mac: `~/Library/Containers/com.vishutdhar.gamendori.appstore` and `~/Library/Containers/com.vishutdhar.koegaki.mac.appstore`. So `~/Library/Application Support/Gamendori` and `~/Library/Application Support/Koegaki` belong to the direct-download builds.
7. `uninstall quit:` names the app's bundle id so an uninstall asks the app to quit first. Homebrew sends that request to any running copy with that bundle id, wherever it lives, so no test on this Mac runs an uninstall of these casks.
8. Koegaki: its login item and any launch agent it registers are named in `uninstall` only if they exist in the shipped build; verify, do not assume. Checked in 1.13.11 (44): the app registers itself with `SMAppService.mainApp` and ships no login item helper and no launch agent. Homebrew's `login_item:` removes items by name or path through System Events and does not unregister an `SMAppService` registration, so the cask names no login item.
9. A cask ships only the default update channel. Appcast items that carry a `sparkle:channel` (for example Koegaki's `canary`) are skipped by the cask and by the version check, so the tap never widens a staged rollout. A promotion (channel tag removed) is what opens the version pull request. Among the default items the cask takes the highest build, as Sparkle does, not the newest by date, and it skips items with no version data or no short version. Homebrew reads an empty `sparkle:channel` element as no channel, so such an item counts as default. An item whose short version is wrong, or inferred by Homebrew from a title such as "Build 300", can still be selected; `brew bump` then fails to download it, the bump job turns red, and a person fixes the feed. A malformed or odd feed fails loudly in the bump job rather than being handled gracefully, because Freedom Terminal owns both feeds. `brew bump` exits 0 when a feed gives no version, so the bump job also runs `scripts/check-livecheck.sh` on `brew livecheck --cask --json` and fails when a cask has no latest version or an error. When two items share a date and one has no version data (for example two undated items), Homebrew's own sort raises before the block runs and livecheck fails; that is Homebrew's behavior, and the cask rules test pins it.
10. An `uninstall_preflight_steps` guard stops the uninstall, with a message, when the app at the target path has an App Store receipt (`Contents/_MASReceipt`) or a bundle id other than the cask's. It always runs, with the literal path as an argument, because Homebrew treats a path that holds `[`, `*`, `?` or `{` as a pattern in `if_path_exists`, and an app folder with such a name would skip a guarded check. The guard reads the receipt and the bundle id; it cannot tell who installed a copy. When it stops an uninstall, the app stays, and Homebrew may drop its trust record for that cask; that is Homebrew's own behavior. Homebrew 7 deprecates the older `uninstall_preflight` block, and its style check requires the steps form.
11. Every cask has a row in the cask rules test's table of apps, every row has a cask, and every install command in the README names a cask.

12. Each bump run is the retry for the one before it. GitHub starts a scheduled run on a best-effort basis and can start it late or drop it, and a short outage of a feed or of the GitHub API during one run can end green with no pull request; the next start opens it. The minute is away from the top of the hour, which GitHub names as a time of high load, and from the quarter hours that many schedules use. A run that finds every cask current opens nothing. Runs never overlap (one concurrency group), and a later run opens no second pull request for a version: `brew bump` skips a version that a pull request already names, and the bump branch is pushed without force. One failure needs a person: when opening the pull request fails after the bump branch was pushed, later runs for that version fail at the push until a person deletes the `bump-<cask>-<version>` branch, after which the next start opens the pull request if the cause of the failure is gone (for example the Actions setting that lets workflows create pull requests is on), or opens the pull request from that branch by hand, which completes the bump. The README maintainer notes give the first route. By decision, the second job starts the tests again on a bump pull request that the bump job itself opened (author `github-actions[bot]`; a pull request that a person opens gets its tests from GitHub, and a maintainer reruns them) when no tests run for its head commit is waiting to start (requested, queued, waiting or pending), running, or ended in success or failure (for example when every run so far was cancelled or timed out): at most one start per open bump pull request per bump run, on free runners. No extra retry logic. Two limits of the platform are handled by a person and written in the README maintainer notes: Homebrew skips a version when an earlier pull request, open or closed, holds the cask name and that version in its title in the form the README maintainer notes give, and opens no bump for a cask while certain pull requests about it are open; and GitHub turns off the schedule after 60 days without repository activity.

13. The guard runs at uninstall only. `brew install --adopt` and `brew bundle` can record a cask over an App Store build that sits at the same path; Homebrew keeps that app and the guard later stops the uninstall, so nothing is lost. This is Homebrew behavior and the README describes it. No install guard.

## Rules for all text in the repository

1. No mention of any AI tool or model anywhere. This rule is checked in review, not by `scripts/check-text.sh`, because a script would have to list the names it bans.
2. No em or en dashes and no emojis. `scripts/check-text.sh` checks this rule and rule 3 in every tracked file.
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
4. No install: `brew fetch --cask` from the local tap downloads each disk image and checks it against the cask checksum, a read-only mount of each image shows the expected app bundle name, bundle id, version and minimum system version (unmount it after), and `brew audit` and `brew livecheck` pass. Never install or uninstall a cask on this Mac, not even into a scratch `--appdir`. A second launchable copy breaks the one-copy rule, and an uninstall's `quit:` acts on the running app by bundle id, so it would quit the owner's copy in `/Applications` or `~/Applications`.
5. The bump workflow, run locally against a cask with a lowered version, produces the correct version and checksum.
6. `brew ruby -- tests/cask_rules_test.rb <tap> --online --changed=<tokens>` passes. It runs each cask's livecheck block on eight appcast fixtures: a canary item above a default item, only channel items, default items out of version order, a title-only item, builds that sort wrong as text, a later build with a lower short version, and two that pin documented behavior (a build-only item whose short version Homebrew infers from its title is selected, and Homebrew's own sort raises on undated items). It checks each cask's app, install name and bundle id against a table in the test, the inventory of casks, table and README, that every uninstall and zap entry is exact, none removes a login item by name, and each zap path lies under `~/Library`, is the cask's own and names no shared folder. It runs the uninstall guard through Homebrew's install-steps runner against fake app folders, including folders whose names hold pattern characters, and checks the enclosure URL logic on generated feeds, including a link equal to the enclosure and a feed fetch that times out. Online, it compares each cask URL with the enclosure URL of the item its livecheck selects: a problem fails a changed cask and is logged for the others.
7. `scripts/check-text.sh`, `scripts/dispatch-bump-tests-test.sh`, `scripts/changed-casks-test.sh`, `scripts/check-text-test.sh`, `scripts/check-livecheck-test.sh`, `scripts/lint-scripts-test.sh`, `scripts/style-tap-test.sh` and `scripts/exit-guard-test.sh` pass.
8. `scripts/lint-scripts.sh` passes: `bash -n` and the pinned shellcheck accept every script. On an Apple silicon Mac it downloads the pinned shellcheck into a temporary folder and installs nothing; on another platform, pass it the path of a shellcheck binary of the pinned version.

## Free-tier note

GitHub Actions minutes are free for public repositories. Each bump run is two short jobs, and a day has eight scheduled runs.
