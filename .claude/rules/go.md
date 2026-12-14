---
paths:
  - "**/*.go"
  - "go.mod"
  - "go.sum"
---

# Go code

- Run `just check` (tidy check, lint, tests) before you call Go work done, and
  `just modernize-check` when you touched many files: CI fails on either.
- New subcommands live in `internal/cli/`, are registered in `root.go`, take
  their output writers from the command (`cmd.OutOrStdout()`), and get a test
  in `root_test.go` or a script test under `internal/cli/testdata/script/`.
- Read configuration through the command's own viper instance, never the
  global `viper` package: tests build several roots in one process.
- Add a dependency only when the standard library cannot reasonably do the
  job, and say why in the PR. Never add `replace` directives, and never set
  `GOFLAGS=-mod=mod`: go.mod and go.sum change only through `go get` and
  `just tidy`.
- Dev tools are not dependencies of the module. A new tool gets its own module
  under `tools/<name>/` (`go -C tools/<name> get -tool <pkg>@<version>`) and a
  variable in the justfile.
- Fuzz targets assert invariants, not fixed outputs; commit a minimized
  crasher under `testdata/fuzz/` before fixing the bug it found.
