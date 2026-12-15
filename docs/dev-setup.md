# Dev station setup

This repository builds and tests the same way on macOS, Linux, native Windows,
WSL 2, a dev container and Claude Code on the web. One script per platform
installs what is missing; `just` is the single entry point after that.

| Dev station | Setup | Recipes run in |
| --- | --- | --- |
| macOS (Apple Silicon or Intel) | `scripts/setup.sh` (uses Homebrew) | bash |
| Linux (Debian, Ubuntu, Fedora) | `scripts/setup.sh` (uses apt or dnf) | bash |
| WSL 2 (Ubuntu) | `scripts/setup.sh` inside WSL | bash |
| Windows 10 and 11 | `scripts/setup.ps1` (uses winget) | Windows PowerShell |
| Dev container or Codespaces | automatic (`.devcontainer/`) | bash |
| Claude Code on the web | automatic (`.claude/hooks/session-start.sh`) | bash |

## Quick start

macOS, Linux and WSL:

```sh
git clone https://github.com/justanotherspy/go-template.git
cd go-template
scripts/setup.sh          # asks before it installs anything
just                      # lists every recipe
just check                # tidy check, lint and tests: run it before you push
```

Windows (PowerShell, not as administrator):

```powershell
git clone https://github.com/justanotherspy/go-template.git
cd go-template
powershell -ExecutionPolicy Bypass -File scripts/setup.ps1
just check
```

`scripts/setup.sh --check` and `scripts/setup.ps1 -Check` (or `just doctor`)
report what is installed and what is missing, and change nothing.

## How versions are pinned

Nothing here depends on what happens to be installed globally:

- **Go.** Any Go from 1.21 on can bootstrap. `go.mod`'s `toolchain` line names
  the exact release this module builds with, and the go command downloads it
  on first use, verified against the Go checksum database. `just` exports
  `GOTOOLCHAIN=auto` when your environment does not set it, so this also works
  where a distribution's Go defaults to `local` in its `go.env`. So the Go
  your package manager installs (apt's 1.22 on Ubuntu 24.04, say) is fine. A
  `GOTOOLCHAIN` set in the environment wins: the official `golang` container
  images set it to `local`.
- **Dev tools** (golangci-lint, govulncheck, goreleaser, actionlint,
  gotestsum, benchstat, gopls) are each pinned in their own Go module under
  `tools/<name>/` and run with `go tool -modfile ...`. They build once into the
  Go build cache, and every machine and CI job runs the same version.
  Renovate keeps them current. `just tools` builds them all ahead of time.
- **just** is installed from its official GitHub release at a pinned version,
  checked against a pinned SHA-256, by `scripts/setup.sh` and, on a Windows
  machine without winget, by `scripts/setup.ps1`. With winget, `setup.ps1`
  installs winget's current just. CI installs the pinned version, and the
  justfile refuses a just older than 1.56.0.
- **Python tools** (zizmor, semgrep in CI) are hash-pinned in
  `.github/requirements/*.txt`. Locally, `just zizmor` runs zizmor through
  `uvx` at the version in that file.

## What the scripts install

Required: Go, Git and just. Recommended, and installed when missing on
macOS and Linux: a C compiler and shellcheck.

The C compiler matters for one thing: the race detector needs cgo. Without a
compiler, `just test` still runs, without `-race`. On Windows, pass
`-WithCompiler` to install WinLibs GCC (about 250 MB). Windows on Arm has no
race detector at all.

Optional tools the recipes use when present:

| Tool | Used by | Install |
| --- | --- | --- |
| [uv](https://docs.astral.sh/uv/) | `just zizmor`, pre-commit | `brew install uv`, `winget install astral-sh.uv`, or the installer on the uv site |
| [pre-commit](https://pre-commit.com) | `just hooks` | `uv tool install pre-commit` |
| PSScriptAnalyzer (and PowerShell 7 on macOS and Linux) | `just lint-powershell` | Windows: `Install-Module PSScriptAnalyzer -Scope CurrentUser` from Windows PowerShell, which runs the recipe. macOS and Linux: install PowerShell 7 (`brew install powershell`), then run that command in `pwsh` |
| [TruffleHog](https://github.com/trufflesecurity/trufflehog) | `just secrets` | `brew install trufflehog` |
| Docker | `just docker-build` | Docker Desktop, or Docker Engine on Linux |
| [GitHub CLI](https://cli.github.com) | releases, PRs | `brew install gh`, `winget install GitHub.cli` |

## Platform notes

### Windows

- Recipes run in Windows PowerShell 5.1, which every Windows install has, so
  neither Git Bash nor WSL is needed. A few recipes are Unix-only (`fuzz-all`,
  `bench-save`, `lint-shell`, `tag`); run those in WSL or let CI run them.
- Line endings are fixed by `.gitattributes`: the checkout is LF whatever
  `core.autocrlf` says, and Go, gofmt and the linters are all happy with LF.
- If a command is not found right after setup, open a new terminal: installers
  change PATH for new sessions only.
- Antivirus real-time scanning slows Go builds noticeably. Excluding the
  repository and `go env GOCACHE` from scanning helps if your policy allows it.

### WSL 2

- Clone into the Linux filesystem (`~/src/...`), not `/mnt/c/...`. Builds on
  the Windows drive are several times slower, and file watching is unreliable.
  `scripts/setup.sh --check` warns when the checkout is on `/mnt`.
- Open the folder from WSL with `code .` (the WSL extension) so the editor,
  gopls and Claude Code all run on the Linux side.
- For `just docker-build`, enable Docker Desktop's WSL integration for your
  distribution, or install Docker Engine inside WSL.

### macOS

- Install [Homebrew](https://brew.sh) first; `scripts/setup.sh` uses it.
- The race detector needs the Xcode Command Line Tools
  (`xcode-select --install`).

### Dev container and Codespaces

`.devcontainer/devcontainer.json` starts from a digest-pinned Ubuntu 24.04
image, adds Go and Claude Code, runs `scripts/setup.sh --yes` and installs
gopls. Claude Code's configuration lives in a named volume, so a rebuild keeps
your login.

## Editors and Claude Code

- `just lsp` installs the pinned gopls into `$(go env GOPATH)/bin` (usually
  `~/go/bin`). The Go installer for Windows puts that directory on PATH;
  Homebrew, apt and dnf do not, so on macOS and Linux add it in your shell
  profile (`export PATH="$(go env GOPATH)/bin:$PATH"`). Claude Code's go-lsp
  plugin and your editor's Go extension both find gopls on PATH, and
  `just doctor` says when it is installed but not on PATH.
- Claude Code picks up `.claude/settings.json`, the path-scoped rules in
  `.claude/rules/`, and the `go-lsp` skills-directory plugin, which gives it
  gopls diagnostics after every edit. See `CLAUDE.md`.
- In Claude Code on the web, `.claude/hooks/session-start.sh` installs just
  and warms the module and tool caches, so `just check` works from the first
  prompt.

## Troubleshooting

- **`go: downloading go1.x.y` on the first command.** Expected: that is the
  pinned toolchain being fetched once.
- **`go: go.mod requires go >= 1.26.0 (running go 1.x; GOTOOLCHAIN=local)`.**
  `GOTOOLCHAIN=local` is set (the official `golang` images set it) and the
  installed Go is older than go.mod's `go` line. Unset it, or run
  `GOTOOLCHAIN=auto just ...`.
- **`go: download go1.x.y ...: toolchain not available`.** The pinned
  toolchain could not be downloaded: check `go env GOPROXY` and that
  `proxy.golang.org` is reachable.
- **Tests run without `-race`.** No C compiler was found (`go env CGO_ENABLED`
  prints 0). See "What the scripts install".
- **`just: command not found` after setup on macOS or Linux.** The script
  installs just into `~/.local/bin` for a non-root user, and prints the line
  to add to your shell profile when that directory is not on PATH. Add it,
  then open a new shell.
- **`gopls` not found after `just lsp`.** Add `$(go env GOPATH)/bin` to PATH
  (see "Editors and Claude Code").
