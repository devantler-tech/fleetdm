# fleetdm

Device management for Devantler Tech company computers with [Fleet](https://fleetdm.com), applied with `fleetctl gitops` in GitHub Actions. It keeps company hardware managed, secure and set up with the tools it needs.

> **Private setup phase.** Platform restored the Fleet server for operator setup. Device enrollment
> and automated configuration apply are paused pending a verified live dry run and rollout approval.

## How it works

This repository holds the declarative configuration for [FleetDM](https://fleetdm.com).

| Trigger                                     | Behavior during setup                                                                        |
|---------------------------------------------|----------------------------------------------------------------------------------------------|
| Pull request, merge group or push to `main` | CI runs server-free validation and requires a clean MegaLinter scan.                         |
| Manual dispatch of the apply workflow       | Applies the full desired state. Use it after live dry-run verification and rollout approval. |

For all configuration options, see the [YAML files reference](https://fleetdm.com/docs/configuration/yaml-files) in the Fleet docs.

## Checking a change during setup

CI requires a clean full-repository MegaLinter scan. The **Validate desired state (no server)** job
checks shell syntax with Bash and ShellCheck, parses the YAML files and confirms that every `path:`
in the global and fleet files exists. Run the same validation locally with the following command.

```bash
bash scripts/validate-desired-state.sh
```

This check covers files and references locally. Report the live dry run as unverified until it has
passed against the approved Fleet endpoint.

## Resume automated apply

1. Prepare the user and credentials in steps 1 and 2 of [Setup](#setup). Verify that the intended
   runner can reach the approved Fleet endpoint.
2. Choose the macOS version the fleet should hold, and set both places that name it to that one target:
   - `macos_updates` in [`fleets/workstations.yml`](fleets/workstations.yml): the `minimum_version`,
     and a `deadline` that is still in the future.
   - The version check in the "Operating system up to date" policy,
     [`lib/macos/policies/os-up-to-date.yml`](lib/macos/policies/os-up-to-date.yml), so a host passes
     only when it meets that same minimum.

   Review the target and deadline before applying the configuration.
3. Run the [live dry run](AGENTS.md#validation) and review the deletion plan for the complete intended
   fleet set.
4. Once the rollout is approved, restore the `push` and `schedule` triggers in
   [`.github/workflows/workflow.yml`](.github/workflows/workflow.yml) together with the live dry-run job
   in [`.github/workflows/ci.yaml`](.github/workflows/ci.yaml).

## Setup

### 1. Create an API-only user

In the Fleet UI, create an API-only user with the **GitOps** role:
- Go to **Settings > Users > Create user**
- Set the role to **GitOps**
- Generate and copy the API token

See [Fleet docs: Create API-only user](https://fleetdm.com/docs/using-fleet/fleetctl-cli#create-api-only-user).

### 2. Add GitHub Actions secrets

Add the following secrets to this repository ([how-to](https://docs.github.com/en/actions/security-guides/using-secrets-in-github-actions#creating-secrets-for-a-repository)):

| Secret                             | Value                                                           |
|------------------------------------|-----------------------------------------------------------------|
| `FLEET_URL`                        | The approved Fleet endpoint accessible from the intended runner |
| `FLEET_API_TOKEN`                  | API token from step 1                                           |
| `FLEET_GLOBAL_ENROLL_SECRET`       | A random secret for global enrollment                           |
| `FLEET_WORKSTATIONS_ENROLL_SECRET` | A random secret for the Workstations team                       |
| `FLEET_WEBHOOK_URL`                | Slack incoming webhook URL for Fleet notifications              |

Generate enrollment secrets with: `openssl rand -hex 32`

### 3. Run the workflow

After the live dry run and rollout approval, run **Apply latest configuration to Fleet** manually
through [Actions](https://docs.github.com/en/actions/managing-workflow-runs/manually-running-a-workflow).

### 4. Enable GitOps mode

Once the workflow runs successfully, enable GitOps mode in the Fleet UI to make the UI read-only:
- Go to **Settings > Integrations > Change management**
- Enable **GitOps mode**

This prevents manual UI changes that would be overridden. See the [GitOps mode guide](https://fleetdm.com/guides/gitops-mode).

### 5. Apple MDM setup (optional)

For full MDM features (OS update enforcement, configuration profiles):

1. In Fleet UI, go to **Settings > Integrations > Mobile device management (MDM)**
2. **Generate APNs CSR** and download it
3. Upload the CSR to [Apple Push Certificates Portal](https://identity.apple.com/pushcert/)
4. Download the signed MDM push certificate and upload it back to Fleet
5. (Optional) Connect **Apple Business Manager** for zero-touch enrollment

> ⚠️ The APNs certificate expires annually. Always renew with the **same Apple ID**.

### 6. Enroll devices

After enrollment is approved, install the Fleet agent (Orbit) on each device. Download the installer
from:
- Fleet UI > **Hosts > Add hosts**
- Or use the enrollment secret with the `fleetctl package` command

## Repository structure

```text
├── .github/
│   ├── dependabot.yaml              # Daily update proposals for the pinned workflow actions
│   └── workflows/
│       ├── workflow.yml             # Apply: manual dispatch
│       └── ci.yaml                  # Server-free validation and the paused live dry run
├── default.yml                      # Global (all fleets) configuration
├── gitops-fleets.sh                 # Apply script
├── scripts/                         # Server-free validation and its self-test
├── fleets/
│   └── workstations.yml             # macOS workstation fleet
└── lib/
    ├── all/
    │   └── agent-options.yml        # osquery agent configuration
    └── macos/
        ├── configuration-profiles/  # .mobileconfig files (OS settings)
        ├── labels/                  # Host labels
        ├── policies/                # osquery compliance policies
        ├── reports/                 # osquery inventory reports
        └── scripts/                 # Bootstrap and remediation scripts
```

## What this manages

### Software (via Fleet-maintained apps)
1Password, Docker Desktop, Google Chrome, Slack, Visual Studio Code, Nextcloud

### OS settings (via configuration profiles)
Security baseline (firewall, passcode, screensaver lock), Dock, Finder, Energy Saver, Login Window

### Compliance policies
Disk encryption (FileVault), Firewall enabled, OS up to date, Gatekeeper enabled, SIP enabled

### Bootstrap scripts
Homebrew + Rosetta 2 installation, CLI tools (from Brewfile), VS Code extensions, dotfile deployment

### OS updates
A minimum macOS version with an install deadline, set in `fleets/workstations.yml` and checked by
the "Operating system up to date" policy. Set both to one target, with a deadline in the future, when
preparing to [resume automated apply](#resume-automated-apply).

## Related

- **Platform infrastructure**: [devantler-tech/platform](https://github.com/devantler-tech/platform) — FleetDM Kubernetes deployment (HelmRelease, MySQL, Redis)
- **Docs**: [Fleet YAML files reference](https://fleetdm.com/docs/configuration/yaml-files)

## License

All rights reserved: you can read this repository, but it is not open source. See the
[copyright notice](LICENSE.md), which also covers third-party material.
