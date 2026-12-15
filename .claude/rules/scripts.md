---
paths:
  - "scripts/**"
  - "install.sh"
  - ".claude/hooks/**"
  - "justfile"
---

# Setup scripts and recipes

- `scripts/setup.sh`, `install.sh` and the hook run on macOS's bash 3.2: no
  associative arrays, no `${var,,}`, no `mapfile`. They must pass
  `just lint-shell` and work as root in a bare container (no sudo).
- `scripts/*.ps1` must run in Windows PowerShell 5.1: no `??`, no ternary, no
  `&&` between commands, and ASCII only (5.1 reads a file without a BOM in the
  system code page). `just lint-powershell` checks 5.1 compatibility.
- A downloaded binary is pinned to a version and checked against a pinned
  SHA-256 in every script that fetches it; bump all of them together.
- justfile recipes run in bash on Unix and in Windows PowerShell on Windows. A
  recipe body must be valid in both, or be split into `[unix]` and `[windows]`
  variants. Give a single-dash flag its value after a space
  (`-coverprofile coverage.out`) or single-quote the whole argument
  (`'-coverprofile=coverage.out'`): PowerShell splits an unquoted `-name=a.b`
  at the dot, and go then quietly gets two arguments. Boolean flags keep the
  `=` form (`-buildvcs=false`): Go does not take their value after a space.
