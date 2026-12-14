# Releasing

A release is a signed, annotated `vX.Y.Z` tag on `main` whose version matches
the `VERSION` file. Pushing the tag runs `.github/workflows/release.yml`, which
does everything else. The template repository itself never releases;
repositories generated from it do.

## Cutting a release

1. **Bump `VERSION`** in a pull request (for example `0.2.0`, or `0.2.0-rc.1`
   for a pre-release) and merge it. release-drafter keeps a draft release
   named `v<VERSION>` with the merged pull requests as its notes; edit the
   notes there if you like.
2. **Tag** the merged commit from an up-to-date `main`:

   ```sh
   git switch main && git pull
   just tag                     # checks main is clean and synced, then git tag -s v<VERSION>
   git push origin v<VERSION>
   ```

   The tag must be signed (`git tag -s`) with a key GitHub knows, so that
   GitHub shows it as verified. A lightweight or unverified tag is refused.
3. **Watch the run.** For a stable version the last job, `cask`, waits for
   you to approve the `release` environment; read the rendered cask in the
   `build` job's `cask` artifact first.

## What the workflow does

| Job | What it checks or produces |
| --- | --- |
| `verify` | The tag is annotated and GitHub-verified, equals `v` + `VERSION`, and points at a commit on `main`. A version with a `-suffix` is a pre-release. |
| `build` | `just test vuln` on the tagged commit, then GoReleaser: archives for Linux, macOS and Windows (amd64 and arm64), `checksums.txt`, an SPDX SBOM per archive and a keyless cosign signature of `checksums.txt`, all uploaded into the draft. Then SLSA build provenance for every archive. The archives are reproducible: the binaries, the man pages and every archive entry carry the commit date, so rebuilding a tag gives byte-identical archives (the SBOMs and the signature differ per run). |
| `publish` | Confirms the draft holds `checksums.txt` and its signature, then publishes it (marked latest unless it is a pre-release). |
| `docker` | Builds the multi-arch image, pushes it to GHCR with the version tags, signs it with cosign and attests its provenance. |
| `cask` | Stable versions only, and only when the `HOMEBREW_TAP` variable is set: after your approval, pushes `Casks/<name>.rb` to the tap with a short-lived token. |

Releases are **immutable** (a repository setting `scripts/repo-settings.sh`
turns on): once published, a release's assets and tag can never change, and a
deleted release's tag can never be reused. That is why every asset goes into a
draft first and the draft is published last. If a run fails before `publish`,
fix the cause and re-run the failed jobs. If anything needs a code change,
release a new version; a tag is never moved.

## Verifying a release

Anyone can check that an archive was built by this repository's release
workflow from the tagged source:

```sh
# Provenance of an archive (GitHub CLI)
gh attestation verify go-template_0.2.0_linux_amd64.tar.gz --repo justanotherspy/go-template

# The signed checksum file, then the archive against it (cosign)
cosign verify-blob checksums.txt \
  --bundle checksums.txt.sigstore.json \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity https://github.com/justanotherspy/go-template/.github/workflows/release.yml@refs/tags/v0.2.0
sha256sum --ignore-missing -c checksums.txt

# The container image
cosign verify ghcr.io/justanotherspy/go-template:0.2.0 \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github.com/justanotherspy/go-template/\.github/workflows/'
```

`install.sh` does the checksum check always, and the cosign check whenever
cosign is installed (`GO_TEMPLATE_REQUIRE_SIGNATURE=1` makes it mandatory).

## One-time setup

Run `scripts/repo-settings.sh` once as a repository admin (and again after
changing a ruleset). It applies the rulesets in `.github/rulesets/`, immutable
releases, the security features and the `release` environment. Then, to
publish a Homebrew cask:

1. Set the repository variable `HOMEBREW_TAP` to your tap repository,
   `<owner>/homebrew-tap` (Settings, Secrets and variables, Actions,
   Variables). With Homebrew's naming, users then install with
   `brew install --cask <owner>/tap/<name>`, as the README shows.
2. Install the [octo-sts](https://github.com/octo-sts/app) GitHub App on the
   tap, and add a trust policy to the tap at
   `.github/chainguard/<repository name>.sts.yaml`:

   ```yaml
   issuer: https://token.actions.githubusercontent.com
   # The subject the release job's OIDC token carries. Repositories use the
   # immutable form with numeric IDs: get them with
   #   gh api repos/<owner>/<repo> --jq '"\(.owner.id) \(.id)"'
   subject: repo:<owner>@<owner id>/<repo>@<repo id>:environment:release
   claim_pattern:
     job_workflow_ref: <owner>/<repo>/\.github/workflows/release\.yml@refs/tags/v.*
   permissions:
     contents: write
   ```

3. If the tap's default branch is protected by a ruleset that requires pull
   requests, add the octo-sts app as a bypass actor there.

No long-lived token is stored anywhere: the job exchanges its OIDC token for a
token scoped to the tap that expires within the hour, and only after a
maintainer approves the environment.
