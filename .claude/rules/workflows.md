---
paths:
  - ".github/workflows/**"
  - ".github/actions/**"
---

# GitHub Actions workflows

- Pin every `uses:` to a full commit SHA with a `# vX.Y.Z` comment; Renovate
  bumps both. Never a tag or a branch.
- `permissions: {}` at the top; grant each job only what it needs.
- `actions/checkout` sets `persist-credentials: false` unless the job pushes.
- Never interpolate `${{ github.event.* }}` or other attacker-controlled
  values straight into `run:`; pass them through `env:` and quote them.
- No caches in jobs that publish (release, docker push): cache poisoning.
- Every job has a `timeout-minutes`.
- Run `just actionlint` and `just zizmor` after any change here.
