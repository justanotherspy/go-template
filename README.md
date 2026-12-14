# go-template

[![CI](https://github.com/justanotherspy/go-template/actions/workflows/ci.yml/badge.svg)](https://github.com/justanotherspy/go-template/actions/workflows/ci.yml)
[![CodeQL](https://github.com/justanotherspy/go-template/actions/workflows/codeql.yml/badge.svg)](https://github.com/justanotherspy/go-template/actions/workflows/codeql.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/justanotherspy/go-template/badge)](https://scorecard.dev/viewer/?uri=github.com/justanotherspy/go-template)
[![Release](https://img.shields.io/github/v/release/justanotherspy/go-template?sort=semver)](https://github.com/justanotherspy/go-template/releases)
[![Go Reference](https://pkg.go.dev/badge/github.com/justanotherspy/go-template.svg)](https://pkg.go.dev/github.com/justanotherspy/go-template)

A Go command-line tool with the dev station, quality gates, supply-chain
security and signed releases wired up from the first commit. It builds and
tests the same way on macOS, Linux, Windows and WSL, and is set up for working
with Claude Code locally and in the cloud.

<!-- TEMPLATE:START -->
## Using this template

This repository is a template: generate a repository from it and everything
below is renamed to match.

1. Click **Use this template**, then **Create a new repository**.
2. A one-shot workflow (`template-cleanup.yml`) rewrites the module path, the
   command directory, the binary name, the env prefix and `CODEOWNERS` to
   match the new repository, then opens a **pull request** with the result.
3. Review and merge it. Delete `.github/workflows/template-cleanup.yml` while
   you are there: an Actions token may not touch files under
   `.github/workflows/`, so the workflow cannot remove itself. Left in place it
   is harmless; it sees the repository is initialized and exits.
4. Run `scripts/repo-settings.sh` once as an admin. It applies the settings a
   template cannot carry: rulesets, immutable releases, secret scanning and
   push protection, private vulnerability reporting, a read-only default
   Actions token, SHA-pinned actions, and the `release` environment.
5. To publish a Homebrew cask, follow "One-time setup" in
   [docs/releasing.md](docs/releasing.md).
6. Start building in `internal/cli/`, and replace `internal/examples/`.

> **For a fully automatic run**, give the workflow a `TEMPLATE_CLEANUP_TOKEN`
> secret holding a PAT with `repo` and `workflow` scope before generating the
> repository (an organization secret is inherited). With it the workflow
> deletes itself in the pull request, and CI runs on that pull request.

> Cloned by hand instead? Replace `justanotherspy/go-template` (module path),
> `go-template` (binary and command directory) and `GO_TEMPLATE` (env prefix)
> throughout, and rename `cmd/go-template`.
<!-- TEMPLATE:END -->

## What you get

**One dev station, every OS.** `just` is the single task runner: its recipes
run in bash on macOS, Linux and WSL and in Windows PowerShell on Windows, so no
Make, Git Bash or WSL is needed on Windows. `scripts/setup.sh` and
`scripts/setup.ps1` install what is missing, and a dev container covers
Codespaces. CI runs the same recipes on all three OSes. See
[docs/dev-setup.md](docs/dev-setup.md).

**Pinned everything.** go.mod's `toolchain` line picks the Go release, and
every dev tool (golangci-lint, govulncheck, goreleaser, actionlint, gotestsum,
gopls) is pinned in its own module under `tools/` and run with `go tool`.
Actions are pinned to commit SHAs, images to digests, Python CI tools to
hashes. Renovate keeps all of it current.

**Quality gates.** golangci-lint v2 with a strict linter set, `go fix`
modernizers, `go mod tidy` checks, tests with the race detector and coverage
(a sticky coverage comment on every PR), script tests (`testscript`),
fuzzing (nightly), `testing/synctest` concurrency tests and benchmarks.
actionlint, zizmor, shellcheck and PSScriptAnalyzer check the workflows and
scripts.

**Security.** CodeQL, Semgrep, govulncheck over the code and the dev tools,
dependency review on PRs, TruffleHog, OpenSSF Scorecard, least-privilege
workflow tokens, gitleaks and private-key checks in pre-commit, rulesets
requiring signed commits and a green CI, and a code-scanning merge gate.

**Releases you can verify.** A signed tag drives an immutable release:
reproducible GoReleaser builds for Linux, macOS and Windows (amd64 and arm64),
SPDX SBOMs, a keyless cosign signature, SLSA build provenance, a signed and
attested multi-arch container image, and a Homebrew cask pushed with a
short-lived token after a maintainer approves.

**Claude Code, locally and in the cloud.** `CLAUDE.md`, path-scoped rules in
`.claude/rules/`, project settings that deny reads of secrets and destructive
git, gopls code intelligence through a project plugin, the
[shuck](https://github.com/justanotherspy/shuck) CI monitor, curated MCP
servers, and a session hook that readies a fresh cloud session.

## Quick start

```sh
scripts/setup.sh        # macOS, Linux, WSL (Windows: scripts/setup.ps1)
just                    # list the recipes
just check              # tidy check, lint, tests: the gate before you push
just run version
```

## Usage

```sh
go-template            # prints help
go-template version    # prints version and build info
go-template --help
```

Configuration comes from, highest precedence first: flags, `GO_TEMPLATE_*`
environment variables (`log.level` is `GO_TEMPLATE_LOG_LEVEL`), a config file,
and defaults. The config file is `--config <file>`, or
`go-template/config.yaml` in the user config directory when it exists
(`~/.config/go-template/config.yaml` on Linux). See
[config.example.yaml](config.example.yaml).

## Install

### Homebrew (macOS)

```sh
brew install --cask justanotherspy/tap/go-template
```

### Install script (macOS, Linux, WSL)

Downloads the release archive for your platform, checks it against
`checksums.txt`, and checks that file's signature when cosign is installed:

```sh
curl -fsSL https://raw.githubusercontent.com/justanotherspy/go-template/main/install.sh | bash
```

Pin a version or directory with `GO_TEMPLATE_VERSION=v0.1.0` and
`GO_TEMPLATE_INSTALL_DIR=...`; `GO_TEMPLATE_REQUIRE_SIGNATURE=1` makes the
signature check mandatory.

### Go, container, or archive

```sh
go install github.com/justanotherspy/go-template/cmd/go-template@latest
docker run --rm ghcr.io/justanotherspy/go-template:latest version
```

Archives for every platform are on the
[releases](https://github.com/justanotherspy/go-template/releases) page.
[docs/releasing.md](docs/releasing.md#verifying-a-release) shows how to verify
an archive's provenance and signature, and the image's.

## Development

`just --list` shows every recipe, grouped. The ones you will use most:

| Recipe | What it does |
| --- | --- |
| `just setup` / `just doctor` | Install the prerequisites / report what is missing |
| `just check` | Tidy check, lint and tests: run before you push |
| `just ci` | Everything the main CI jobs run |
| `just fmt` / `just lint` | Format / lint with golangci-lint |
| `just test` | Tests with coverage (and the race detector when cgo is available) |
| `just cover` | Per-function coverage from the last test run |
| `just fuzz <target> <pkg>` | Fuzz one target |
| `just bench` / `just profile` | Benchmarks / CPU and memory profiles |
| `just build` / `just run <args>` | Build into `./bin` / run the CLI |
| `just audit` | govulncheck (the code and every dev tool), actionlint and zizmor |
| `just snapshot` | A full local GoReleaser build, unsigned |
| `just hooks` | Install the pre-commit hooks |

[CONTRIBUTING.md](CONTRIBUTING.md) covers the workflow and
[CLAUDE.md](CLAUDE.md) the layout and conventions.

## Claude Code

- **`CLAUDE.md`** and **`.claude/rules/`**: the conventions, with extra rules
  that load only when Claude touches Go code, workflows or scripts.
- **`.claude/settings.json`**: allows the everyday commands (`just`, `go`,
  read-only git), asks before `git push`, and denies reading `.env` files,
  keys and credential directories, force pushes, `--no-verify` commits and
  hard resets.
- **`.claude/hooks/session-start.sh`**: in Claude Code on the web, installs
  just and gopls and builds the pinned tools, so a fresh session can run
  `just check` at once. It does nothing on your own machine.
- **`.claude/skills/go-lsp/`**: a project plugin that wires the pinned gopls
  into Claude Code for diagnostics after every edit, definitions and
  references. Install gopls with `just lsp`.
- **Plugins**: the [shuck](https://github.com/justanotherspy/shuck) plugin from
  the [justanotherspy/claude-plugins](https://github.com/justanotherspy/claude-plugins)
  marketplace watches this branch's pull request and reports CI failures with
  the failing step's logs, review comments and stale action pins as they
  happen. It needs the `shuck` binary on PATH.

### MCP servers

[`.mcp.json`](.mcp.json) registers a curated set of
[MCP](https://modelcontextprotocol.io) servers; Claude Code asks before it
uses project servers, and `/mcp` shows their status. No secret is committed:
each server reads its token from an environment variable, and a server whose
token is missing simply does not connect.

| Server | What it is for | Setup |
| --- | --- | --- |
| `github` | Issues, PRs, CI and code search on GitHub | Export `GITHUB_MCP_TOKEN`, a [fine-grained PAT](https://github.com/settings/personal-access-tokens) scoped to the repositories you need |
| `linear` | Linear issues and projects | Export `LINEAR_API_KEY`, or drop the header and use `/mcp` sign-in |
| `context7` | Current, version-specific library docs | Export `CONTEXT7_API_KEY` from [context7.com](https://context7.com/dashboard) |
| `sprite` | [sprites.dev](https://sprites.dev) sandboxes | Export `SPRITES_TOKEN` |
| `semgrep` | Security scanning from the conversation | Install semgrep (`uv tool install semgrep`); `SEMGREP_APP_TOKEN` is optional |
| `fly` | Fly.io apps | Install [flyctl](https://fly.io/docs/flyctl/) and `fly auth login`; `FLY_API_TOKEN` is optional |

Delete the entries you do not use.

## Releasing

Bump `VERSION` in a PR, merge it, then `just tag` and push the tag. The
release workflow verifies the signed tag, builds and signs everything into a
draft, publishes it, and pushes the container image and the cask. Details,
one-time setup and verification: [docs/releasing.md](docs/releasing.md).

## Security

See [SECURITY.md](SECURITY.md) to report a vulnerability privately and for the
hardening in place.

## License

[MIT](LICENSE)
