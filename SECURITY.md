# Security Policy

## Supported versions

Only the latest release gets fixes. Please upgrade before reporting.

## Reporting a vulnerability

**Do not open a public issue for a security vulnerability.**

Report it privately with GitHub's [private vulnerability reporting][report]
("Report a vulnerability" on the Security tab). Only the maintainer sees it.
Please include what is affected and how, steps or a proof of concept, and the
version.

You will get an acknowledgement within a few days and updates as a fix
progresses. Once a fix ships, the advisory is published and you are credited
unless you would rather not be.

[report]: https://github.com/justanotherspy/go-template/security/advisories/new

## Verifying what you download

Every release is built by the release workflow from a signed tag, and its
assets can never change once published (immutable releases).

- `checksums.txt` lists every archive and SBOM and carries a keyless
  [cosign][cosign] signature (`checksums.txt.sigstore.json`) tied to the
  release workflow and tag.
- Every archive has SLSA build provenance: `gh attestation verify <archive>
  --repo justanotherspy/go-template`.
- The container image is signed with cosign and has provenance too.

[docs/releasing.md](docs/releasing.md#verifying-a-release) has the exact
commands. `install.sh` checks the checksum always, and the signature whenever
cosign is installed.

## Hardening in place

- **Code**: CodeQL and Semgrep on every pull request, govulncheck over the
  code and every pinned dev tool in CI and weekly, fuzzing nightly, and
  dependency review failing any pull request that adds a vulnerable
  dependency.
- **Secrets**: GitHub secret scanning with push protection, TruffleHog in CI,
  gitleaks and private-key checks in the pre-commit hooks, and Claude Code
  settings that deny reading `.env` files and keys.
- **Supply chain**: every action pinned to a commit SHA, container base images
  pinned to digests, dev tools pinned in checksum-verified Go modules, Python
  CI tools pinned by hash, all updated by Renovate with a release-age delay.
  OpenSSF Scorecard runs weekly.
- **CI**: workflows start with no token permissions and grant each job only
  what it needs; zizmor and actionlint audit them.
- **Repository**: rulesets require signed commits, pull requests and a green
  CI on `main`, keep release tags immutable, and gate merges on code scanning.

[cosign]: https://github.com/sigstore/cosign
