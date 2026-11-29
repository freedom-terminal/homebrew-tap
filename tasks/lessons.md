# Lessons

One line per lesson: the mistake, the rule that prevents it, the date.

- An unquoted shell variable is not split into words by zsh, so a list of formula names reached `brew` as one argument and the command did nothing. Pipe lists through `xargs` or use an array. (2026-11-29)
- A test `brew uninstall --cask` ran Homebrew's autoremove and uninstalled 13 orphaned formulae on the owner's Mac, which broke virtual environments built on the removed Pythons; one (icu4c@77) could not be reinstalled because homebrew/core had disabled it. Set `HOMEBREW_NO_AUTOREMOVE=1`, `HOMEBREW_NO_INSTALL_CLEANUP=1` and `HOMEBREW_NO_AUTO_UPDATE=1` on every local install or uninstall test. (2026-11-29)
- `brew style` on a tap, a `.sh` file or a workflow file installs or upgrades shellcheck, shfmt and actionlint with `latest: true`. Locally run `brew style` only on cask files and call the installed linters directly; CI may run the full `brew style <tap>`. (2026-11-29)
- Installed scratch copies of Gamendori and Koegaki to test the casks, which broke the one-installed-copy rule and put a second Koegaki next to a build under an evidence clock. Verify a cask with `brew fetch --cask`, a read-only mount of the disk image, `brew audit`, `brew style` and `brew livecheck`; never `brew install --cask` on this Mac. (2026-11-29)
- An App Store build id such as `com.vishutdhar.koegaki.mac.appstore` begins with the direct build id, so a prefix or glob entry in `uninstall` or `zap` would hit the App Store build. Keep every entry an exact string; `tests/cask_rules_test.rb` enforces it. (2026-11-29)
- Homebrew 7 deprecates `preflight`, `postflight`, `uninstall_preflight` and `uninstall_postflight` blocks, and `brew style` rejects them; write `*_steps` stanzas instead. (2026-11-29)
- `brew audit --except=livecheck_version` still reports a feed version mismatch, because `livecheck_https_availability` calls the same check; exclude both. (2026-11-29)
- `brew` passes only `HOMEBREW_*` variables through to Ruby, and `brew ruby` reads flags such as `--online` as its own; name local harness variables `HOMEBREW_*` and pass script arguments after `--`. (2026-11-29)
- A pull request that a workflow opens with `GITHUB_TOKEN` gets `pull_request` runs in an approval-required state, not no runs. Any logic that looks for earlier runs must ignore `action_required`, cancelled, skipped and stale runs. (2026-11-29)
- Homebrew's install steps treat any path that holds `[`, `*`, `?` or `{` as a pattern in `if_path_exists`, so a guard wrapped in it was skipped for an app folder named like `Apps [Work]`. Run a guard check with the literal path as an argument. (2026-11-29)
- A test that took its expected bundle id from the cask's own `quit:` would pass a typo copied into both places. Keep expected values in the test itself. (2026-11-29)
- A list of changed files must fail safe: a push compared the tip with itself and found nothing to audit. When the base is empty, unknown or shares no history, treat every cask as changed. (2026-11-29)
- Requiring each livecheck item's URL to equal the cask's download URL, plus a drift check and a daily feed job to cover what that rule hid, produced three new defects in review. We own both feeds, so an odd feed should make the bump job fail loudly; do not add machinery to handle it gracefully. (2026-11-29)
- A push range that rolls a branch back makes the merge base equal the pushed tip, so the diff is empty. In push mode, require the before commit to be an ancestor of the tip, or treat every cask as changed. (2026-11-29)
- A checker that took fetched text could not show what a fetch timeout does, and a timeout failed unrelated pull requests. Pass the fetch in, so a test can make it raise. (2026-11-29)
- `brew bump` and even `brew livecheck --json` exit 0 for a feed that yields no version, such as a maintenance page; only the JSON says "Unable to get versions". Check livecheck's JSON, not its exit status. (2026-11-29)
