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

Homebrew 7 loads casks only from taps you trust. When you install a cask by its full name, as above, Homebrew trusts that one cask for you and prints `Trusted cask freedom-terminal/tap/koegaki`.

To use short names such as `brew install --cask koegaki`, or to run `brew info` on a cask before you install it, trust the whole tap once:

```sh
brew trust freedom-terminal/tap
```

To trust one cask only:

```sh
brew trust --cask freedom-terminal/tap/koegaki
```

## Updates

Each app updates itself from inside the app, so you do not need Homebrew to get new versions. The casks say so (`auto_updates true`). `brew upgrade` replaces one of these apps only when the copy on your Mac is older than the cask; when the app has already updated itself, Homebrew leaves it alone.

The tap follows each app's release feed. Once a day an automated check compares every cask with its feed, and when a cask is behind it opens a pull request with the new version and checksum. A person reviews and merges that pull request; nothing merges by itself. Early releases that an app offers only to Macs that opt in never reach the tap.

## Uninstall

```sh
brew uninstall --cask koegaki
```

This quits the app before removing it. To also remove its settings and history, add `--zap`:

```sh
brew uninstall --cask --zap koegaki
```

Koegaki keeps its speech models in `~/Library/Application Support/FluidAudio`. Other apps built on the same speech library can use that folder too, so `--zap` leaves it in place.

## Support

Email support@freedom-terminal.com.

## For maintainers

- `.github/workflows/tests.yml` runs `brew style`, `brew readall` and `brew audit --cask --strict --online` on every pull request and on every push to `main`. It also runs `tests/cask_rules_test.rb`, which fails if a cask's livecheck block would pick an early-release item or if an uninstall or zap entry holds a glob character or could match an App Store build's `.appstore` path.
- `.github/workflows/bump.yml` runs daily and on demand. It runs `brew bump`, which opens one pull request for each cask that is behind its feed, and then starts the tests workflow on each new bump pull request. It needs only the built-in `GITHUB_TOKEN`. In the repository settings, under Actions, General, Workflow permissions, turn on "Allow GitHub Actions to create and approve pull requests", or the bump workflow cannot open its pull requests.
- Each cask's `livecheck` block skips feed items that carry a Sparkle channel, so the tap ships what a new download from the app's website gets.

---

A Freedom Terminal product. [freedom-terminal.com](https://freedom-terminal.com)
