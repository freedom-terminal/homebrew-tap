# Freedom Terminal Homebrew tap

Install Freedom Terminal Mac apps with [Homebrew](https://brew.sh).

| App | Install command | Website |
| --- | --- | --- |
| Gamendori | `brew install --cask freedom-terminal/tap/gamendori` | [gamendori.com](https://gamendori.com) |
| Koegaki | `brew install --cask freedom-terminal/tap/koegaki` | [koegaki.com](https://koegaki.com) |

Each cask installs the same disk image that the app's own download page and in-app updater use. This tap stores no apps of its own.

## Install

Run the install command for the app you want, for example:

```sh
brew install --cask freedom-terminal/tap/koegaki
```

Homebrew adds this tap the first time you install from it.

## One-time trust step

Homebrew 7 loads casks only from taps you trust. When you install a cask by its full name, as above, Homebrew adds the tap, trusts that one cask for you and prints `Trusted cask freedom-terminal/tap/koegaki`. You need nothing else.

To use short names such as `brew install --cask koegaki`, or to run `brew info` on a cask before you install it, add the tap and trust the cask once:

```sh
brew tap freedom-terminal/tap
brew trust --cask freedom-terminal/tap/koegaki
```

Trusting one cask is enough for that cask. To trust every cask in this tap, now and in the future, run `brew trust freedom-terminal/tap` after `brew tap` instead.

A Mac that still has the older `vishutdhar/gamendori` tap gets an ambiguity error for the short name `gamendori`, because both taps have that cask. Use the full name, `freedom-terminal/tap/gamendori`. Do not untap the older tap while Gamendori is installed from it: `brew untap` offers to uninstall the casks that came from that tap.

## Updates

Each app updates itself from inside the app, so you do not need Homebrew to get new versions. The casks say so (`auto_updates true`). `brew upgrade` replaces one of these apps only when the copy on your Mac is older than the cask; when the app has already updated itself, Homebrew leaves it alone.

The tap follows each app's release feed. An automated check is scheduled every three hours, and GitHub starts only some of those runs. Each run compares every cask with its feed, and when a cask is behind it opens a pull request with the new version and checksum, normally within about half a day of the release. A person reviews and merges that pull request; nothing merges by itself. Early releases that an app offers only to Macs that opt in never reach the tap.

## If the App Store build is already installed

Gamendori is also sold on the Mac App Store, and that build has the same app name. When `/Applications/Gamendori.app` is the App Store build, a plain `brew install --cask` stops because an app is already there. With `--adopt`, which `brew bundle` uses, Homebrew keeps the App Store build and records the cask as installed; it does not replace the app. Homebrew also sets the permissions of that app and can ask for an administrator password to do so; without it the command fails and does not record Gamendori as installed. Nothing is lost: `brew uninstall --cask gamendori` then stops at the App Store receipt and leaves the app in place. To use the direct-download build when Homebrew has no record of the cask yet, delete the App Store build first, then install the cask. When Homebrew already recorded the cask over the App Store build, move that app out of the Applications folder, then run `brew reinstall --cask freedom-terminal/tap/gamendori`; a plain install does nothing there, because Homebrew sees the cask as installed.

## Uninstall

```sh
brew uninstall --cask koegaki
```

This asks the app to quit before removing it. First, Homebrew checks the app in your Applications folder. If it has an App Store receipt, or a bundle id other than the one this cask installs, the uninstall stops with a message and the app stays where it is. The check reads the receipt and the bundle id; it cannot tell who installed a copy.

When the check stops an uninstall, Homebrew may also drop its trust record for that cask. That is Homebrew's own behavior. To trust the cask again, run `brew trust --cask freedom-terminal/tap/koegaki` (or `gamendori`).

To also remove the app's settings and history, add `--zap`:

```sh
brew uninstall --cask --zap koegaki
```

Koegaki keeps its speech models in `~/Library/Application Support/FluidAudio`. Other apps built on the same speech library can use that folder too, so `--zap` leaves it in place.

## Support

Email support@freedom-terminal.com.

## For maintainers

- `.github/workflows/tests.yml` runs on every pull request and on every push to `main`: a text rules check, `scripts/lint-scripts.sh` (`bash -n` and the pinned shellcheck on every script under `scripts/`), `scripts/style-tap.sh` (`brew style` on every cask, every workflow file and every Markdown file), `brew readall`, `brew audit --cask --strict --online` for every cask without the feed version check, the full audit for each cask the change touches (on a push, the casks changed since the commit before the push; on a pull request, since it left its base branch; when that range cannot be worked out, every cask), `tests/cask_rules_test.rb --online` and the script tests. The cask rules test fails if a livecheck block would pick an early-release item, a lower build or an incomplete item, if a cask's app or bundle id differs from the table in the test, if an uninstall or zap entry holds a glob character, could match an App Store build's `.appstore` path or names a shared folder, or if the uninstall guard lets Homebrew remove an app with an App Store receipt or another bundle id. For the casks a change touches it also fails when the cask URL differs from its appcast enclosure; for the other casks it logs that.
- `scripts/lint-scripts.sh` checks every file under `scripts/`, at any depth, with `bash -n` and then with shellcheck 0.12.0; every file there must be a script named `.sh`. shellcheck runs with `--norc` and without `SHELLCHECK_OPTS`, so no rc file, no `.editorconfig` and no `SHELLCHECK_OPTS` changes the checks. With no argument it downloads that release's Apple silicon build from the koalaman/shellcheck releases on GitHub into a temporary folder, stops unless its sha256 matches the one written in the script, and installs nothing; on another platform, pass it the path of a shellcheck 0.12.0 binary. In the tests workflow, `scripts/lint-scripts-test.sh --online` also downloads the release and lints a tree of clean scripts with two planted findings, one in a script three folders down and one in a script whose first line does not start with `#!`, which the lint gives to shellcheck directly like every other script: the lint must fail with the reports of both findings and nothing else; the workflow's own lint step is the clean run that must pass. To move to a newer shellcheck, change the version and the sha256 in `scripts/lint-scripts.sh` and in `scripts/lint-scripts-test.sh`, which states the pin and the reports of both planted findings on its own, in one pull request of its own.
- `scripts/style-tap.sh` passes to `brew style` every `.rb` file under `Casks/`, at any depth, every `.yml` file directly in `.github/workflows/` and every Markdown file outside `.git` (under the extensions the script takes from rubocop-md), all after `--`, and no script, so in the tests workflow Homebrew's shell style and new shellcheck and shfmt releases do not judge the scripts. Homebrew's own configuration and command-line options decide what `brew style` inspects and which messages it ignores; to see the current rules, read Homebrew's `.rubocop.yml` and `style.rb`. It passes plain paths only and stops with a message, before `brew style` runs, on any listed file it does not pass: each cask, workflow and Markdown path, as listed from the checkout, may hold only ASCII letters, digits, dot, underscore, dash and slash, no folder or file name in it may start with `-`, and the file's own name may not start with a dot (a folder such as `.github/` is fine). It passes casks named `.rb` and workflows named `.yml` only, in small letters, and no workflow named `actionlint`, whatever the case of its extension; it also stops on an empty cask or workflow list, on a symbolic link anywhere outside `.git`, and on a checkout folder whose physical path holds one of `* ? [ ] { }` or `\`. It lists the files from a walk of the checkout, so each folder name is spelled as on disk, and takes casks only under a folder spelled `Casks` and workflows only in one spelled `.github/workflows`; under any other spelling, such as `casks` or `.GitHub`, the list is empty and the script stops, on any disk. A Markdown name whose extension is not one of rubocop-md's, which are in small letters, such as `x.MD`, is not listed. Neither script runs when the path it is called by, or the folder part of that path, is a symbolic link, and `scripts/style-tap.sh` does not run with a file named `.rubocop` at the checkout's root. Both scripts check the files in the checkout and do not read git's index: on a disk that ignores case, two tracked paths that differ only in case, such as `docs/Guide.md` and `docs/guide.md`, are one file, so the scripts see one; a pull request that adds such a pair shows both in its diff for the reviewer. `scripts/lint-scripts.sh` stops, before it runs anything, on a file under `scripts/` that is not named `.sh`, on `scripts` being a symbolic link, on a symbolic link under it, on a script whose name starts with `-`, on finding no script and on a script that `bash -n` rejects. actionlint, which `brew style` runs on the workflow files, checks their `run:` blocks with a shellcheck that `brew style` chooses, not the pinned one; to see how it chooses, read `ensure_installed!` in Homebrew's `formula.rb`.
- A release always raises the short version, because Homebrew compares short versions: a higher build with a lower short version gets no bump pull request. A release must never replace the bytes at a published download URL; a rebuild gets a new short version. If it happens anyway, open a pull request by hand with the new checksum.
- `.github/workflows/bump.yml` is scheduled every three hours, at 41 minutes past (00:41, 03:41 and so on, UTC), and runs on demand. Its first job runs `brew bump`, which opens one pull request for each cask that is behind its feed, then fails if livecheck gave no version for any cask (`scripts/check-livecheck.sh`), because `brew bump` exits 0 when a feed gives no version. If a second release lands while a bump pull request is open under the title Homebrew gave it (`<cask> <version>`), Homebrew keeps the old pull request and opens none for the new release: close the older pull request without landing it, and the next start, or a run by hand, opens the new one. Do not land the older one: the feed has moved on, so the audit on `main` would fail on its version. GitHub starts a scheduled run on a best-effort basis and can start it late or drop it, and a run that hits a short outage of a feed or of the GitHub API can end green without a pull request; the next start is the retry. The schedule asks for a start every three hours, but GitHub started 5 of the 15 scheduled runs in the first 45 hours (December 4 to 6, 2026), about 6 to 11 hours apart. So a release normally reaches a bump pull request within about half a day; a late or dropped start makes it later, and GitHub gives no upper bound. To open the pull request at once after a release, start the run by hand: `gh workflow run bump.yml -R freedom-terminal/homebrew-tap`. Runs never overlap, and a run opens no second pull request for a version that already has one. Homebrew opens no bump pull request for a version when a pull request in this repository, open or closed, has a title of this form, in any case, where "space" means any white space: the cask name at the start of the title or after a space, then a colon, a comma or a space, and later the version, which stands right after that mark or after a space and is followed by a colon, a comma, a space or the end of the title: "koegaki 1.13.14" and "Update koegaki to 1.13.14" both count; "koegaki-1.13.14" and "Update koegaki to 1.13.14." (with a final period) do not. While a pull request is open whose title starts with the cask name and a space and holds no colon followed by a space, Homebrew opens no bump for that cask at all. So after closing a bump pull request without merging it, make that version's pull request by hand (edit `version` and `sha256` in the cask), and keep cask names out of the titles of other pull requests. GitHub turns off scheduled workflows in a public repository after 60 days without repository activity: when that happens, turn the Bump workflow on again under Actions (or with `gh workflow enable bump.yml`) and run it once. GitHub holds the tests run of a pull request opened with the built-in `GITHUB_TOKEN` until a person approves it, so a second job, with no write access to contents or pull requests, starts the tests workflow on each new bump pull request. In the repository settings, under Actions, General, Workflow permissions, turn on "Allow GitHub Actions to create and approve pull requests" before the first bump run, or the bump workflow cannot open its pull requests. If a run pushed a `bump-<cask>-<version>` branch but opened no pull request, fix what stopped the pull request (for example the setting above), then delete that branch; the next run creates it again with its pull request.
- Each cask's `livecheck` block takes the highest build among complete feed items without a Sparkle channel, so the tap ships what a new download from the app's website gets. A feed item with a wrong short version makes `brew bump` fail and the bump run turn red; fix the feed, then rerun it.

---

A Freedom Terminal product. [freedom-terminal.com](https://freedom-terminal.com)
