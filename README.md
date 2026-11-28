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

## Updates

Each app updates itself from inside the app, so you do not need Homebrew to get new versions. The casks say so (`auto_updates true`). `brew upgrade` replaces one of these apps only when the copy on your Mac is older than the cask; when the app has already updated itself, Homebrew leaves it alone.

The tap follows each app's release feed. Once a day an automated check compares every cask with its feed, and when a cask is behind it opens a pull request with the new version and checksum. A person reviews and merges that pull request; nothing merges by itself. Early releases that an app offers only to Macs that opt in never reach the tap.

## Uninstall

```sh
brew uninstall --cask koegaki
```

This asks the app to quit before removing it. If the app in your Applications folder is not the copy Homebrew installed, for example the App Store build, the uninstall stops with a message and leaves that app in place.

To also remove the app's settings and history, add `--zap`:

```sh
brew uninstall --cask --zap koegaki
```

Koegaki keeps its speech models in `~/Library/Application Support/FluidAudio`. Other apps built on the same speech library can use that folder too, so `--zap` leaves it in place.

## Support

Email support@freedom-terminal.com.

## For maintainers

- `.github/workflows/tests.yml` runs on every pull request and on every push to `main`: a text rules check, `brew style`, `brew readall`, `brew audit --cask --strict --online` for every cask without the feed version check, the full audit for each cask the change touches, `tests/cask_rules_test.rb --online` and the script tests. The cask rules test fails if a livecheck block would pick an early-release item or a lower build, if an uninstall or zap entry holds a glob character or could match an App Store build's `.appstore` path, if the uninstall guard lets Homebrew remove a copy it did not install, or if a cask URL differs from its appcast enclosure.
- `.github/workflows/bump.yml` runs daily and on demand. Its first job runs `brew bump`, which opens one pull request for each cask that is behind its feed. GitHub holds the tests run of a pull request opened with the built-in `GITHUB_TOKEN` until a person approves it, so a second job, with no write access to contents or pull requests, starts the tests workflow on each new bump pull request. In the repository settings, under Actions, General, Workflow permissions, turn on "Allow GitHub Actions to create and approve pull requests", or the bump workflow cannot open its pull requests.
- Each cask's `livecheck` block takes the highest build among feed items without a Sparkle channel, so the tap ships what a new download from the app's website gets.

---

A Freedom Terminal product. [freedom-terminal.com](https://freedom-terminal.com)
