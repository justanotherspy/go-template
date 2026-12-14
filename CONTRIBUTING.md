# Contributing

Thanks for taking the time to contribute. This covers the basics.

## Set up

Any of macOS, Linux, Windows or WSL works. [docs/dev-setup.md](docs/dev-setup.md)
has the details; in short:

```sh
scripts/setup.sh      # Windows: powershell -ExecutionPolicy Bypass -File scripts/setup.ps1
just                  # lists every recipe
just hooks            # optional: the pre-commit hooks (needs pre-commit)
```

## Workflow

1. Branch off `main`.
2. Make the change, with tests where it makes sense. A user-visible CLI change
   gets a script test under `internal/cli/testdata/script/`.
3. Run the gate before you push:

   ```sh
   just fmt
   just check      # tidy check, lint, tests
   ```

   `just ci` runs everything the main CI jobs run.
4. Open a pull request, fill in the template, and get CI green. CI runs on
   macOS, Linux and Windows. Pull requests are squash-merged.

## Commits and pull request titles

Use conventional-commit titles (`feat:`, `fix:`, `docs:`, `chore:`, ...): the
pull request title becomes the squashed commit, and release-drafter uses the
labels it implies to group the release notes. Commits on `main` must be signed;
the squash merge GitHub makes is.

## Conventions

- Go 1.26 or newer; go.mod's `toolchain` line fetches the exact build
  toolchain on demand.
- Keep `just lint` and `just modernize-check` clean.
- New subcommands go under `internal/cli/` and are registered in `root.go`.
- Ask before adding a dependency: say in the pull request why the standard
  library is not enough.
- [CLAUDE.md](CLAUDE.md) has the full layout and conventions.

## Bugs, ideas and security issues

Open an issue with one of the [issue forms][issues]. For a security
vulnerability, follow the [security policy](SECURITY.md) instead: never a
public issue. Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).

[issues]: https://github.com/justanotherspy/go-template/issues/new/choose
