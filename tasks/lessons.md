# Lessons

One line per lesson: the mistake, the rule that prevents it, the date.

- An unquoted shell variable is not split into words by zsh, so a list of formula names reached `brew` as one argument and the command did nothing. Pipe lists through `xargs` or use an array. (2026-11-29)
- A test `brew uninstall --cask` ran Homebrew's autoremove and uninstalled 13 orphaned formulae on the owner's Mac, which broke virtual environments built on the removed Pythons; one (icu4c@77) could not be reinstalled because homebrew/core had disabled it. Set `HOMEBREW_NO_AUTOREMOVE=1`, `HOMEBREW_NO_INSTALL_CLEANUP=1` and `HOMEBREW_NO_AUTO_UPDATE=1` on every local install or uninstall test. (2026-11-29)
- `brew style` on a tap, a `.sh` file or a workflow file installs or upgrades shellcheck, shfmt and actionlint with `latest: true`. Locally run `brew style` only on cask files and call the installed linters directly; CI may run the full `brew style <tap>`. (2026-11-29)
