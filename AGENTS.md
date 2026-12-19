# AGENTS.md — fleetdm

This is the canonical instruction file for changes to the Fleet GitOps configuration. The shared
portfolio contract lives in
[`devantler-tech/monorepo`](https://github.com/devantler-tech/monorepo/blob/main/AGENTS.md); this file
records only repository-specific facts.

## What this repository owns

This repository is the declarative Fleet configuration for the suite's managed devices. The global
configuration, fleet definitions, policies, reports, scripts and configuration profiles are applied
to Fleet as one desired-state bundle.

Read the repository visibility from GitHub before each run. While it is private, do not copy file
contents, device or account details, validation output, or inventory into a public issue, project,
pull request, comment or report.

## Maintenance

### Validation

The full validation path is:

```sh
fleetctl config set --address "$FLEET_URL" --token "$FLEET_API_TOKEN"
FLEET_DRY_RUN_ONLY=true ./gitops-fleets.sh
```

It requires `fleetctl`, the Fleet connection variables and the secret-backed variables consumed by
the configuration. When restoring the pull-request dry run, use the same pinned upstream Fleet
GitOps action as the apply workflow and set `dry-run-only: "true"`.

Platform restored Fleet for private setup. While device rollout is paused, CI runs
`bash scripts/validate-desired-state.sh` and its self-test in **Validate desired state (no server)**.
It checks shell syntax, shellcheck, YAML parsing and referenced paths. Report the live Fleet dry run
as unverified until it passes against the approved endpoint. The live dry run is the gate for
resuming apply.

### Apply flow

`.github/workflows/workflow.yml` is the apply path. It currently runs only by manual dispatch and
applies the configuration through the pinned upstream Fleet GitOps action. Restore its `main` push
and nightly schedule together with the pull-request dry-run job after live dry-run verification
and rollout approval. Keep the guidance in the README and both workflows aligned.

This repository has no package or tag release. A successful apply is the delivery event. Treat the
`--delete-other-fleets` behavior as destructive: keep it enabled only when the complete intended
fleet set is present and a live dry run has shown the deletion plan.

### Protected boundaries

- No tracked file is generated. Edit the desired-state files directly; do not introduce generated
  copies as competing sources of truth.
- Never commit Fleet tokens, enrollment secrets, webhook URLs, device identifiers or exported live
  inventory. Workflows receive credentials only through GitHub Actions secrets.
- Provision SSH keys, Kubernetes credentials and Talos credentials through their approved
  per-user or per-device enrollment paths. Fleet scripts manage credential-free configuration.
- Files under `lib/macos/scripts/` and `lib/macos/configuration-profiles/` execute on or configure
  managed devices. Changes require an explicit user outcome and review for security and recovery.
- Paths referenced from the global or fleet YAML are part of the apply contract. Rename or remove a
  referenced policy, report, script or profile only in the same change that updates every reference.
- Keep third-party actions pinned to immutable commit SHAs and preserve least-privilege workflow
  permissions. Dependabot (`.github/dependabot.yaml`) checks those pins for updates daily. Keep
  the apply and dry-run Fleet action pins identical when both jobs are active.
