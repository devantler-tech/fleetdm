# AGENTS.md — fleetdm

This is the canonical instruction file for changes to the Fleet GitOps configuration. The shared
portfolio contract lives in
[`devantler-tech/monorepo`](https://github.com/devantler-tech/monorepo/blob/main/AGENTS.md); this file
records only repository-specific facts.

## What this repository owns

This repository is the declarative Fleet configuration for the suite's managed devices. `deploy/config/default.yml`
and the policies, reports, scripts and configuration profiles it names are applied to Fleet as one
desired-state bundle. The server runs Fleet's free tier: declare nothing that needs Premium, because
Fleet refuses it or skips it without failing.

Read the repository visibility from GitHub before each run. While it is private, do not copy file
contents, device or account details, validation output, or inventory into a public issue, project,
pull request, comment or report.

## Maintenance

### Validation

CI runs two checks. Run both before opening a pull request; the second needs Docker and `kubectl`.

```sh
bash scripts/validate-desired-state.sh # shell, YAML and referenced paths
bash scripts/test-apply.sh             # runs the job against a throwaway Fleet server and reads it back
```

Keep the version in `deploy/cron-job.yaml` and `scripts/test-apply.sh` equal to the server that
Platform deploys.

### Apply flow

A `fix` or `feat` commit on `main` makes a release: `release.yaml` tags it, and `cd.yaml` publishes
`deploy/` as a signed artifact. Platform applies the newest release, and its job runs
`fleetctl gitops` every six hours. While `APPLY` in `deploy/cron-job.yaml` is `"false"`, it only does a
dry run. Set it to `"true"` only after the maintainer approved the dry run against the real server.

An apply is destructive: Fleet deletes what the files do not declare and resets every setting they
leave out. Every file that `default.yml` names must also be listed in `deploy/kustomization.yaml`.

### Protected boundaries

- No tracked file is generated. Edit the desired-state files directly; do not introduce generated
  copies as competing sources of truth.
- Never commit Fleet tokens, enrollment secrets, webhook URLs, device identifiers or exported live
  inventory. The job reads its credentials from a Secret that Platform creates from OpenBao.
- Provision SSH keys, Kubernetes credentials and Talos credentials through their approved
  per-user or per-device enrollment paths. Fleet scripts manage credential-free configuration.
- The `*.sh` and `*.mobileconfig` files in `deploy/config/` execute on or configure managed devices.
  Changes require an explicit user outcome and review for security and recovery.
- Paths referenced from `default.yml` are part of the apply contract. Rename or remove a
  referenced file only in the same change that updates every reference.
- Keep third-party actions pinned to immutable commit SHAs and preserve least-privilege workflow
  permissions. Dependabot (`.github/dependabot.yaml`) checks those pins for updates daily.
