# CLAUDE.md

How to work in this repository. `README.md` is the user's view,
`docs/dev-setup.md` the dev station, `docs/releasing.md` the release flow.

## What this is

A Go command-line application built with
[Cobra](https://github.com/spf13/cobra) and
[Viper](https://github.com/spf13/viper), with CI, linting, security scanning
and a signed, immutable release pipeline. It is developed on macOS, Linux,
Windows and WSL, and every task goes through the justfile so they all behave
the same.

<!-- TEMPLATE:START -->
This repository is a template. A repository generated from it is initialized
by `.github/workflows/template-cleanup.yml`, which rewrites
`justanotherspy/go-template`, `go-template` and `GO_TEMPLATE` in every text
file outside `.github/workflows/` (and `ghcr.io/justanotherspy/go-template` and
`justanotherspy/tap/` to the new owner's lower-case names), renames
`cmd/go-template`, strips these TEMPLATE blocks and opens a pull request (see
"Using this template" in `README.md`). So, when editing the template:

- **No workflow names the project** (an Actions token may not push workflow
  changes, so the rewrite skips them). Workflows derive names at run time; the
  only exceptions are the guards that compare against the template itself
  (`release.yml`'s `verify`, the cleanup job).
- **Every name a generated repository needs changed is spelled one of those
  three ways**, and no new path carries the name (the cleanup only renames
  `cmd/go-template`).
- Template-only prose goes between the TEMPLATE markers, on lines of their own.
<!-- TEMPLATE:END -->

## Layout

```
cmd/go-template/      main package: build info, signal handling, calls internal/cli
cmd/gen-docs/         generates shell completions and man pages (just docs)
internal/cli/         command tree, config loading, logging; tests + testdata/script
internal/examples/    reference tests: fuzzing, benchmarks, testing/synctest
tools/<name>/         one Go module per pinned dev tool, run with `go tool -modfile`
scripts/              setup.sh, setup.ps1, lint-powershell.ps1, repo-settings.sh
docs/                 dev-setup.md, releasing.md
.github/workflows/    CI, release, docker, CodeQL, Semgrep, Scorecard, zizmor, ...
.github/rulesets/     branch and tag rulesets, applied by scripts/repo-settings.sh
.claude/              settings, rules/, hooks/session-start.sh, skills/go-lsp
.devcontainer/        dev container (Codespaces)
justfile              every developer and CI task
VERSION               the next release's version
```

## Commands

`just` lists every recipe. The essentials:

| Recipe | Purpose |
| --- | --- |
| `just setup` / `just doctor` | Install prerequisites / report what is missing |
| `just check` | tidy-check + lint + test: the gate before every push |
| `just ci` | tidy-check, lint, modernize-check, test, build, vuln, vuln-tools |
| `just fmt` / `just lint` / `just lint-fix` | golangci-lint fmt / run / run --fix |
| `just modernize` / `just modernize-check` | `go fix` modernizers: apply / fail on a diff |
| `just tidy` / `just tidy-check` | `go mod tidy` over the module and every tools/ module |
| `just test` / `just test-short` | Coverage (+ race when cgo works) / quick |
| `just fuzz <Target> <pkg> [time]` / `just fuzz-all` | Fuzz one / all targets |
| `just bench` / `just profile` / `just benchstat` | Benchmarks and profiles |
| `just build` / `just run <args>` / `just docs` | Build / run / completions and man pages |
| `just vuln` / `just vuln-tools` / `just audit` | govulncheck: the code / the tools/ binaries / both + actionlint + zizmor |
| `just actionlint` / `just lint-shell` / `just lint-powershell` | Workflow and script linters |
| `just release-check` / `just snapshot` / `just tag` | GoReleaser check / local build / signed tag |

Recipes run in bash on Unix and in Windows PowerShell on Windows; a recipe
whose body is not valid in both has `[unix]` and `[windows]` variants. The
Unix-only ones are `fuzz-all`, `bench-save`, `lint-shell` and `tag`. Write
single-dash flag values after a space (`-modfile tools/x/go.mod`) or quote the
whole argument: PowerShell splits an unquoted `-flag=a.b` at the dot. Boolean
flags keep `-name=false`, which has no dot.

## Conventions

- Go **1.26+** (`go 1.26.0` in go.mod). The `toolchain` line pins the exact
  build toolchain; the justfile exports `GOTOOLCHAIN=auto` so it is fetched on
  demand. Bump `toolchain` when a Go patch fixes a govulncheck finding.
- **Dev tools are not dependencies of the module.** Each lives in
  `tools/<name>/go.mod` (`go -C tools/<name> get -tool <pkg>@<version>`), has a
  variable in the justfile, and is run with `go tool -modfile ...`. Never
  `go install ...@latest` in a recipe or workflow.
- **Every action is pinned to a full commit SHA** with a `# vX.Y.Z` comment,
  every workflow starts at `permissions: {}`, checkouts set
  `persist-credentials: false`, publishing jobs use no caches, and every job
  has a timeout. `just actionlint` and `just zizmor` must stay clean.
- `renovate.json` extends the shared `local>justanotherspy/renovate` preset
  and holds only this repo's rules: the just pin (three places, plus hashes
  Renovate cannot fill in), the TruffleHog scanner image pin, the Python hold
  for semgrep, a release-age delay.
- Lint must pass (`just lint`) and the tree must stay modernized
  (`just modernize-check`); CI fails on either.
- New subcommands go in `internal/cli/`, registered in `root.go`. Commands
  write to `cmd.OutOrStdout()` / `cmd.ErrOrStderr()` and read config from the
  root's own viper instance (never the global), so tests can build many roots.
- Build metadata (`version`, `commit`, `date`) lives in `package main`, set by
  `-ldflags` in releases; local builds fall back to the VCS stamp.
- Scripts: `scripts/setup.sh`, `install.sh` and the hook stay bash 3.2
  compatible (macOS); `scripts/*.ps1` stay Windows PowerShell 5.1 compatible
  and ASCII. A downloaded binary is pinned to a version and a SHA-256.
- Conventional commit titles (`feat:`, `fix:`, `docs:`, `chore:`): PRs are
  squash-merged and release-drafter groups the notes by label.

## Testing, fuzzing and profiling

`internal/examples/` is reference code: each convention below shown on a tiny
pure function (`NormalizeKey`) and a tiny concurrency helper (`PollUntil`).
Replace or delete it when you build real packages; nothing imports it.

- **Coverage.** `just test` writes `coverage.out` over `./internal/...`. CI
  posts a sticky per-PR comment and a job summary. It is report-only.
- **Script tests.** `internal/cli/testdata/script/*.txtar` drive the real
  binary through `testscript`; add one for any user-visible CLI behavior.
- **Fuzzing.** `FuzzXxx` targets next to the code, seeded with `f.Add`, assert
  invariants. Seeds run under `just test`; `fuzz.yml` runs `just fuzz-all`
  nightly. Commit a minimized crasher under `testdata/fuzz/<FuzzXxx>/`, then
  fix the bug.
- **`testing/synctest`.** Use `synctest.Test(t, func(t *testing.T){...})` with
  `synctest.Wait()` for time-dependent concurrent code: deterministic, no real
  sleeps.
- **Benchmarks.** `for b.Loop() { ... }` with `b.ReportAllocs()`. `just
  bench-save` on the old and new revision, then `just benchstat`.

## Dev station and Claude Code

- `scripts/setup.sh` (macOS, Linux, WSL) and `scripts/setup.ps1` (Windows)
  install what is missing; `--check` / `-Check` (`just doctor`) only reports.
  CI's `bootstrap` job runs setup.sh in a bare Ubuntu 24.04 container.
- `.claude/settings.json`: allow, ask and deny rules (no reading secrets, no
  force push, no `--no-verify`), and the SessionStart hook. Project allow
  rules do not apply in cloud sessions; deny and ask rules and hooks do.
- `.claude/hooks/session-start.sh` runs only in Claude Code on the web
  (`CLAUDE_CODE_REMOTE=true`): setup.sh, gopls, then the tools build in the
  background. It never fails the session.
- `.claude/rules/*.md` hold path-scoped rules for Go code, workflows and
  scripts.
- `.claude/skills/go-lsp/` wires gopls into Claude Code (`go-lsp@skills-dir`,
  after the workspace-trust prompt). The binary comes from `just lsp`.
- The shuck plugin reports this branch's CI failures, reviews and stale pins
  as notifications. Do not poll CI in a shell; act on the notification, or run
  `shuck` to pull the failing step's logs.

## Release process

A signed, annotated `vX.Y.Z` tag on `main` matching `VERSION` triggers
`release.yml`: verify the tag, test, GoReleaser into a draft (archives,
checksums, SBOMs, cosign signature), SLSA provenance, publish, push the signed
image, then the Homebrew cask after the `release` environment is approved.
Releases are immutable, so a fix is always a new version; never move a tag.
To release: bump `VERSION` in a PR, merge, `just tag`, push the tag. Full
details and the one-time setup are in `docs/releasing.md`.
