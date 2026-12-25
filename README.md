# fleetdm

Device management for Devantler Tech company computers with [Fleet](https://fleetdm.com), applied with `fleetctl gitops` in GitHub Actions. It keeps company hardware managed, secure and set up with the tools it needs.

> **Private setup phase.** Platform restored the Fleet server for operator setup. Device enrollment
> and automated configuration apply are paused pending a verified live dry run and rollout approval.

## How it works

This repository holds the declarative configuration for [FleetDM](https://fleetdm.com).

| Trigger                                     | Behavior during setup                                                                        |
|---------------------------------------------|----------------------------------------------------------------------------------------------|
| Pull request, merge group or push to `main` | CI validates the files, applies them to a throwaway Fleet server and runs MegaLinter.        |
| Manual dispatch of the apply workflow       | Applies the full desired state. Use it after live dry-run verification and rollout approval. |

For all configuration options, see the [YAML files reference](https://fleetdm.com/docs/configuration/yaml-files) in the Fleet docs.

### Free tier

The Fleet server runs the free tier. It has one configuration for all hosts, in `default.yml`. These
need Fleet Premium, so this repository does not declare them:

- separate fleets: `fleetctl` skips their files and still reports success
- installing or updating apps
- enforcing macOS updates and disk encryption: policies report both instead
- the read-only GitOps mode in the Fleet UI: do not change settings there, the next apply resets them

## Checking a change during setup

CI requires a clean full-repository MegaLinter scan. The **Validate desired state (no server)** job
checks shell syntax with Bash and ShellCheck, parses the YAML files and confirms that every `path:`
in `default.yml` exists. **Apply to a throwaway Fleet server** applies the configuration to the Fleet
version that production runs and checks that Fleet stored all of it. Run both locally; the second
needs Docker.

```bash
bash scripts/validate-desired-state.sh
bash scripts/test-apply.sh
```

Report the live dry run as unverified until it has passed against the approved Fleet endpoint.

## Resume automated apply

1. Prepare the user and credentials in steps 1 and 2 of [Setup](#setup). Verify that the intended
   runner can reach the approved Fleet endpoint.
2. Choose the lowest macOS version a host should run, and set it in the "Operating system up to date"
   policy, [`lib/macos/policies/os-up-to-date.yml`](lib/macos/policies/os-up-to-date.yml).
3. Run the [live dry run](AGENTS.md#validation) and review what it would change and delete.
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

| Secret                       | Value                                                           |
|------------------------------|-----------------------------------------------------------------|
| `FLEET_URL`                  | The approved Fleet endpoint accessible from the intended runner |
| `FLEET_API_TOKEN`            | API token from step 1                                           |
| `FLEET_GLOBAL_ENROLL_SECRET` | A random secret that hosts enroll with                          |
| `FLEET_WEBHOOK_URL`          | Address that receives Fleet's notifications as JSON             |

Generate the enrollment secret with: `openssl rand -hex 32`

### 3. Run the workflow

After the live dry run and rollout approval, run **Apply latest configuration to Fleet** manually
through [Actions](https://docs.github.com/en/actions/managing-workflow-runs/manually-running-a-workflow).

### 4. Apple MDM setup (optional)

Fleet needs this before it accepts the configuration profiles:

1. In Fleet UI, go to **Settings > Integrations > Mobile device management (MDM)**
2. **Generate APNs CSR** and download it
3. Upload the CSR to [Apple Push Certificates Portal](https://identity.apple.com/pushcert/)
4. Download the signed MDM push certificate and upload it back to Fleet
5. Uncomment `apple_settings` in [`default.yml`](default.yml). In the same change, give the server in
   [`scripts/test-apply.sh`](scripts/test-apply.sh) throwaway Apple certificates: without them it
   refuses the profiles too.

The screen lock policy fails until then: only the profile sets what it checks.

> ⚠️ The APNs certificate expires annually. Always renew with the **same Apple ID**.

### 5. Enroll devices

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
│       └── ci.yaml                  # Validation and the apply test
├── default.yml                      # The configuration
├── scripts/                         # Validation, its self-test and the apply test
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

### Compliance policies
Disk encryption (FileVault), firewall, macOS version, Gatekeeper, SIP, guest account, automatic login,
remote login, automatic updates and screen lock. Fleet sends a notification when a host fails one.

### Reports
Homebrew packages, system information, failed logins, disk usage, battery, network, USB devices and
top processes

### Bootstrap scripts
Homebrew + Rosetta 2 installation, CLI tools (from Brewfile), VS Code extensions, dotfile deployment

### OS settings (once Apple MDM is on)
Security baseline (firewall, passcode, screensaver lock), Dock, Finder, Energy Saver, Login Window

## Related

- **Platform infrastructure**: [devantler-tech/platform](https://github.com/devantler-tech/platform) — FleetDM Kubernetes deployment (HelmRelease, MySQL, Redis)
- **Docs**: [Fleet YAML files reference](https://fleetdm.com/docs/configuration/yaml-files)

## License

All rights reserved: you can read this repository, but it is not open source. See the
[copyright notice](LICENSE.md), which also covers third-party material.
