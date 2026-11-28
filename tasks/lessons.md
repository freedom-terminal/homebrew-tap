# Lessons

One line per lesson: the mistake, the rule that prevents it, the date.

- An unquoted shell variable is not split into words by zsh, so a list of formula names reached `brew` as one argument and the command did nothing. Pipe lists through `xargs` or use an array. (2026-11-29)
