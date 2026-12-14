# go-template tasks. Run `just` to list them, `just <recipe>` to run one.
#
# One entry point on every dev station: macOS, Linux and WSL run recipes in
# bash; native Windows runs them in Windows PowerShell, so no Git Bash or WSL
# is needed there (Git for Windows does not put bash on PATH, and a bare
# `bash` can resolve to the WSL launcher). Most recipes are a single command
# that reads the same in both shells; the few that cannot be are written
# twice, as [unix] and [windows] variants. CI runs these same recipes, so a
# green `just ci` locally predicts a green CI run.
#
# Write a single-dash flag's value after a space (`-modfile tools/x/go.mod`,
# `-coverprofile coverage.out`) or single-quote the whole argument: PowerShell
# ends an unquoted `-name` token at the first `.`, so `-coverprofile=coverage.out`
# reaches go as two arguments. Boolean flags keep the `=` form
# (`-buildvcs=false`), which is safe without a dot. `--name=value` flags are
# not affected.
#
# Dev tools are not installed globally. Each one is pinned in its own Go module
# under tools/<name>/ (go.mod + go.sum, checksum-verified against the Go
# checksum database, updated by Renovate) and run with `go tool`, which builds
# it once into the Go build cache. Every machine and CI job runs the same
# version, whatever happens to be on PATH.

set minimum-version := '1.56.0'
set lazy

# A bare `just` lists the recipes.
set default-list

[unix]
set shell := ["bash", "-euo", "pipefail", "-c"]

[windows]
set shell := ["powershell.exe", "-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command"]

# Let go.mod's `toolchain` line select, and download checksum-verified, the Go
# release this module builds with, also where a distribution's Go defaults to
# GOTOOLCHAIN=local in its go.env. A GOTOOLCHAIN set in your environment still
# wins: the official golang container images and CI's setup-go set it to local,
# so each CI matrix job tests the Go it installed.
export GOTOOLCHAIN := env("GOTOOLCHAIN", "auto")

binary := "go-template"
main_pkg := "./cmd/" + binary
exe := if os_family() == "windows" { ".exe" } else { "" }

# Local builds are labelled as such; only the release pipeline stamps a plain
# version. Commit and date come from the VCS stamp `go build` embeds.
version := trim(read("VERSION"))
dev_ldflags := "-s -w -X main.version=" + version + "-dev"

# The race detector needs cgo, and cgo needs a C compiler. `go env CGO_ENABLED`
# says 0 when there is none (a bare Windows install, a minimal container), and
# the tests then run without -race instead of failing. Windows on Arm has no
# race detector at all.
race := if os() + "-" + arch() == "windows-aarch64" { "" } else if trim(`go env CGO_ENABLED`) == "1" { "-race" } else { "" }

actionlint := "go tool -modfile tools/actionlint/go.mod actionlint"
benchstat := "go tool -modfile tools/benchstat/go.mod benchstat"
golangci_lint := "go tool -modfile tools/golangci-lint/go.mod golangci-lint"
goreleaser := "go tool -modfile tools/goreleaser/go.mod goreleaser"
gotestsum := "go tool -modfile tools/gotestsum/go.mod gotestsum"
govulncheck := "go tool -modfile tools/govulncheck/go.mod govulncheck"

# zizmor is a Python tool, hash-pinned in .github/requirements/zizmor.txt for
# CI; locally it runs through uvx at the same version.
zizmor_version := replace_regex(read(".github/requirements/zizmor.txt"), '(?s).*\nzizmor==([^ \r\n]+).*', '$1')

# ---- setup ------------------------------------------------------------------

# Install the prerequisites for this OS, then build the pinned tools
[group('setup')]
[unix]
setup:
    ./scripts/setup.sh

# Install the prerequisites for this OS, then build the pinned tools
[group('setup')]
[windows]
setup:
    ./scripts/setup.ps1

# Check the prerequisites and report what is missing
[group('setup')]
[unix]
doctor:
    ./scripts/setup.sh --check

# Check the prerequisites and report what is missing
[group('setup')]
[windows]
doctor:
    ./scripts/setup.ps1 -Check

# Build every pinned dev tool into the Go build cache (the first run takes a few minutes)
[group('setup')]
tools: (_tool "actionlint") (_tool "benchstat") (_tool "golangci-lint") (_tool "goreleaser") (_tool "gotestsum") (_tool "govulncheck")

[private]
_tool name:
    @go tool -modfile tools/{{ name }}/go.mod -n {{ name }}
    @go list -modfile tools/{{ name }}/go.mod -f '{{{{ .ImportPath }} {{{{ .Module.Version }}' tool

# Install the pinned gopls for editors and Claude Code (into $(go env GOPATH)/bin, which must be on PATH)
[group('setup')]
lsp:
    go install -modfile tools/gopls/go.mod golang.org/x/tools/gopls

# Install the git pre-commit hooks (requires pre-commit)
[group('setup')]
hooks:
    pre-commit install --install-hooks

# ---- quality ----------------------------------------------------------------

# Format code (gofmt + goimports via golangci-lint)
[group('quality')]
fmt:
    {{ golangci_lint }} fmt

# Run golangci-lint
[group('quality')]
lint:
    {{ golangci_lint }} run

# Run golangci-lint and apply its fixes
[group('quality')]
lint-fix:
    {{ golangci_lint }} run --fix

# Run go vet
[group('quality')]
vet:
    go vet ./...

# Apply the go fix modernizers in place
[group('quality')]
modernize:
    go fix ./...

# Fail if go fix would modernize anything
[group('quality')]
modernize-check:
    go fix -diff ./...

# Tidy go.mod and go.sum of the module and of every tools/ module
[group('quality')]
tidy: (_each-tool-module "mod tidy")
    go mod tidy

# Fail if any go.mod or go.sum is not tidy
[group('quality')]
tidy-check: (_each-tool-module "mod tidy -diff")
    go mod tidy -diff

[private]
[unix]
_each-tool-module args:
    for d in tools/*/; do echo ">> $d"; go -C "$d" {{ args }}; done

[private]
[windows]
_each-tool-module args:
    foreach ($d in Get-ChildItem tools -Directory) { Write-Host ">> $($d.Name)"; go -C $d.FullName {{ args }}; if ($LASTEXITCODE) { exit $LASTEXITCODE } }

# Lint GitHub Actions workflows (and their run: blocks, when shellcheck is installed)
[group('quality')]
actionlint:
    {{ actionlint }}

# Lint the shell scripts (requires shellcheck)
[group('quality')]
[unix]
lint-shell:
    shellcheck install.sh scripts/*.sh .claude/hooks/*.sh

# Lint the PowerShell scripts with PSScriptAnalyzer (skipped locally without pwsh; required in CI)
[group('quality')]
[unix]
lint-powershell:
    #!/usr/bin/env bash
    set -euo pipefail
    if ! command -v pwsh >/dev/null 2>&1; then
        if [ -n "${CI:-}" ]; then echo "pwsh is required in CI" >&2; exit 1; fi
        echo "pwsh not found: skipping the PowerShell lint (install PowerShell 7 to run it)"
        exit 0
    fi
    pwsh -NoLogo -NoProfile -NonInteractive -File scripts/lint-powershell.ps1

# Lint the PowerShell scripts with PSScriptAnalyzer
[group('quality')]
[windows]
lint-powershell:
    ./scripts/lint-powershell.ps1

# ---- test -------------------------------------------------------------------

# Run the tests with coverage (and the race detector when cgo is available)
[group('test')]
test:
    go test {{ race }} -covermode atomic -coverpkg ./internal/... -coverprofile coverage.out ./...

# Run the tests quickly: no race detector, no coverage, -short
[group('test')]
test-short:
    go test -short ./...

# Run the tests with readable output (gotestsum)
[group('test')]
test-pretty:
    {{ gotestsum }} -- {{ race }} -covermode atomic -coverpkg ./internal/... -coverprofile coverage.out ./...

# Print per-function coverage from the last `just test`
[group('test')]
cover:
    go tool cover -func coverage.out

# Open the HTML coverage report from the last `just test`
[group('test')]
cover-html:
    go tool cover -html coverage.out

# Actively fuzz one target, e.g. `just fuzz FuzzNormalizeKey ./internal/examples 1m`
[group('test')]
fuzz target pkg time="30s":
    go test -run '^$' -fuzz '^{{ target }}$' -fuzztime {{ time }} {{ pkg }}

# Briefly fuzz every target in the module (the nightly workflow runs this)
[group('test')]
[unix]
fuzz-all time="1m":
    #!/usr/bin/env bash
    set -euo pipefail
    for pkg in $(go list ./...); do
        for fn in $(go test -list '^Fuzz' "$pkg" | grep -E '^Fuzz' || true); do
            echo ">> fuzzing $fn ($pkg) for {{ time }}"
            go test -run '^$' -fuzz "^$fn\$" -fuzztime "{{ time }}" "$pkg"
        done
    done

# Run benchmarks, e.g. `just bench BenchmarkNormalizeKey ./internal/examples`
[group('test')]
bench pattern="." pkg="./..." time="1s":
    go test -run '^$' -bench '{{ pattern }}' -benchmem -benchtime {{ time }} {{ pkg }}

# Sample benchmarks into a file for benchstat (run on the old and the new revision)
[group('test')]
[unix]
bench-save file="bench-new.txt" pattern="." count="6" pkg="./...":
    go test -run '^$' -bench '{{ pattern }}' -benchmem -count {{ count }} {{ pkg }} | tee {{ file }}

# Compare two benchmark samples with benchstat
[group('test')]
benchstat old="bench-old.txt" new="bench-new.txt":
    {{ benchstat }} {{ old }} {{ new }}

# Write CPU and memory profiles of a benchmark (open with `go tool pprof -http=: cpu.prof`)
[group('test')]
profile pattern="." pkg="./internal/examples":
    go test -run '^$' -bench '{{ pattern }}' -benchmem -cpuprofile cpu.prof -memprofile mem.prof -o bench.test{{ exe }} {{ pkg }}

# ---- build ------------------------------------------------------------------

# Build the binary into ./bin
[group('build')]
build:
    go build -trimpath -ldflags '{{ dev_ldflags }}' -o bin/{{ binary }}{{ exe }} {{ main_pkg }}

# Install the binary with go install
[group('build')]
install:
    go install -trimpath -ldflags '{{ dev_ldflags }}' {{ main_pkg }}

# Run the CLI, e.g. `just run version`
[group('build')]
run *args:
    go run {{ main_pkg }} {{ args }}

# Generate shell completions (./completions) and man pages (./man)
[group('build')]
docs:
    go run ./cmd/gen-docs

# Build a local container image
[group('build')]
docker-build tag="dev":
    docker build --build-arg VERSION={{ version }}-dev --build-arg COMMIT={{ trim(`git rev-parse HEAD`) }} --build-arg DATE={{ trim(`git log -1 --format=%cI`) }} -t {{ binary }}:{{ tag }} .

# Run the local container image, e.g. `just docker-run dev version`
[group('build')]
docker-run tag="dev" *args:
    docker run --rm {{ binary }}:{{ tag }} {{ args }}

# ---- security ---------------------------------------------------------------

# Scan for known vulnerabilities reachable from this code (govulncheck)
[group('security')]
vuln:
    {{ govulncheck }} ./...

# The dev tools run on dev machines, in CI and in the release job, so a
# vulnerable linter or releaser is a supply-chain risk. Binary mode scans each
# tool as `go tool` built it, with the toolchain go.mod pins, so the standard
# library is the one that actually runs. It is kept apart from `vuln` so that
# a tool finding never hides the code scan, and so that the release job, which
# runs `just vuln`, gates only on what ships.

# Scan every tools/ binary for known vulnerabilities
[group('security')]
[unix]
vuln-tools:
    rc=0; for d in tools/*/; do t=$(basename "$d"); echo ">> $t"; {{ govulncheck }} -mode binary "$(go tool -modfile "${d}go.mod" -n "$t")" || rc=1; done; exit "$rc"

# Scan every tools/ binary for known vulnerabilities
[group('security')]
[windows]
vuln-tools:
    $rc = 0; foreach ($d in Get-ChildItem tools -Directory) { Write-Host ">> $($d.Name)"; $bin = go tool -modfile (Join-Path $d.FullName 'go.mod') -n $d.Name; if ($LASTEXITCODE) { $rc = 1; continue }; {{ govulncheck }} -mode binary $bin; if ($LASTEXITCODE) { $rc = 1 } }; exit $rc

# Audit the GitHub Actions workflows with zizmor (through uvx, at the pinned version)
[group('security')]
zizmor:
    uvx zizmor@{{ zizmor_version }} --min-severity=low .github/workflows

# Scan the working tree for secrets (requires trufflehog)
[group('security')]
secrets:
    trufflehog --no-update filesystem . --results=verified,unknown --fail

# Run the security checks: govulncheck (code and tools), actionlint and zizmor
[group('security')]
audit: vuln vuln-tools actionlint zizmor

# ---- release ----------------------------------------------------------------

# Validate the GoReleaser configuration
[group('release')]
release-check:
    {{ goreleaser }} check

# Build every release archive into ./dist (nothing is signed or published)
[group('release')]
snapshot:
    {{ goreleaser }} release --snapshot --clean --skip=sign,sbom

# Create the signed tag v<VERSION> on an up-to-date main (it is not pushed)
[group('release')]
[unix]
tag:
    #!/usr/bin/env bash
    set -euo pipefail
    tag="v{{ version }}"
    [ "$(git rev-parse --abbrev-ref HEAD)" = main ] || { echo "releases are tagged on main"; exit 1; }
    git diff --quiet && git diff --cached --quiet || { echo "the working tree is not clean"; exit 1; }
    git fetch --quiet origin main --tags
    [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "main is not in sync with origin/main"; exit 1; }
    if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then echo "$tag already exists: bump VERSION first"; exit 1; fi
    git tag -s "$tag" -m "$tag"
    echo "created the signed tag $tag; publish it with: git push origin $tag"

# Create the signed tag v<VERSION> on an up-to-date main (it is not pushed)
[group('release')]
[windows]
tag:
    Write-Error 'just tag runs in bash: run it from WSL, macOS or Linux'; exit 1

# ---- aggregates -------------------------------------------------------------

# The fast gate before you push: tidy, lint, test
[group('aggregate')]
check: tidy-check lint test

# What the main CI jobs run
[group('aggregate')]
ci: tidy-check lint modernize-check test build vuln vuln-tools

# Remove build artifacts
[group('aggregate')]
[unix]
clean:
    rm -rf bin dist completions man coverage.out cpu.prof mem.prof bench.test bench-*.txt

# Remove build artifacts
[group('aggregate')]
[windows]
clean:
    @('bin', 'dist', 'completions', 'man', 'coverage.out', 'cpu.prof', 'mem.prof', 'bench.test.exe', 'bench-*.txt') | Where-Object { Test-Path $_ } | Remove-Item -Recurse -Force
