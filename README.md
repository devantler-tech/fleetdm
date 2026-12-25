# fleetdm

Device management for Devantler Tech company computers with [Fleet](https://fleetdm.com). It keeps company hardware managed, secure and set up with the tools it needs.

> **Private setup phase.** No device is enrolled, and the platform does not apply this configuration
> yet. Both wait for the rollout approval ([roadmap](https://github.com/devantler-tech/fleetdm/issues/4)).

## How it works

[`deploy/`](deploy) holds the whole configuration and a job that applies it. A commit on
`main` that makes a release (`fix`, `feat` or a dependency update, not `docs` or `chore`) publishes
the directory, signed. The platform applies the release, and the job runs `fleetctl gitops`, Fleet's
own tool, every six hours. So Fleet always returns to what this repository says: do not change
settings in the Fleet UI, the next run resets them.

An apply is destructive: Fleet deletes what the files do not declare and resets every setting that
they leave out.

For all configuration options, see the [YAML files reference](https://fleetdm.com/docs/configuration/yaml-files) in the Fleet docs.

### Free tier

The Fleet server runs the free tier. It has one configuration for all hosts, in
[`default.yml`](deploy/config/default.yml). These need Fleet Premium, so this repository does not
declare them:

- separate fleets: `fleetctl` skips their files and still reports success
- installing or updating apps
- enforcing macOS updates and disk encryption: policies report both instead
- the read-only GitOps mode in the Fleet UI
- the limited **GitOps** role for the job's API key: it needs an administrator's key instead

## Checking a change

CI requires a clean full-repository MegaLinter scan. The **Validate desired state (no server)** job
checks shell syntax with Bash and ShellCheck, parses the YAML files and confirms that every `path:`
in `default.yml` exists and is published. **Apply to a throwaway Fleet server** runs the published job
against the Fleet version that production runs and compares what Fleet stored with the files. Run
both locally; the second needs Docker and `kubectl`.

```bash
bash scripts/validate-desired-state.sh
bash scripts/test-apply.sh
```

## Setup

The steps that cannot be declared in Git.

### 1. Create the job's API key

In the Fleet UI, create an API-only user with the **Admin** role under **Settings > Users**, and copy
its API token. See [Fleet docs: Create API-only user](https://fleetdm.com/docs/using-fleet/fleetctl-cli#create-api-only-user).

Store it in the platform's OpenBao, in the record `apps/fleetdm/config` under `api-token`. The same
record holds `enroll-secret`, the secret that devices enroll with.

### 2. Review the first dry run

The job starts with `APPLY` set to `"false"`: it reports what it would do on the real server, and
changes nothing. List the runs and read the log of the newest successful one, above all what it would
delete:

```bash
kubectl -n fleet-config get jobs --sort-by=.metadata.creationTimestamp
kubectl -n fleet-config logs job/<name>
```

Compare the settings in the Fleet UI with [`default.yml`](deploy/config/default.yml) too, because the
log does not list each setting that would be reset. Once the result is approved, set `APPLY` to
`"true"` in [`cron-job.yaml`](deploy/cron-job.yaml).

### 3. Choose the lowest macOS version

Set the lowest version that a device should run in the "Operating system up to date" policy, in
[`policies.yml`](deploy/config/policies.yml).

### 4. Apple MDM setup (optional)

Fleet needs this before it accepts the configuration profiles:

1. In Fleet UI, go to **Settings > Integrations > Mobile device management (MDM)**
2. **Generate APNs CSR** and download it
3. Upload the CSR to [Apple Push Certificates Portal](https://identity.apple.com/pushcert/)
4. Download the signed MDM push certificate and upload it back to Fleet
5. Uncomment `apple_settings` in [`default.yml`](deploy/config/default.yml) and add the profiles to
   [`kustomization.yaml`](deploy/kustomization.yaml). In the same change, give the server in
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
├── deploy/                    # Published as the signed release
│   ├── kustomization.yaml     # Lists the published files
│   ├── cron-job.yaml          # Applies the configuration
│   └── config/
│       ├── default.yml        # The configuration; names the files below
│       ├── policies.yml       # Compliance policies
│       ├── reports.yml        # Inventory reports
│       ├── labels.yml         # Host labels
│       ├── agent-options.yml  # osquery agent configuration
│       ├── *.sh               # Bootstrap scripts
│       └── *.mobileconfig     # OS settings, unpublished until Apple MDM is on
└── scripts/                   # Validation, its self-test and the apply test
```

## What this manages

### Compliance policies
Disk encryption (FileVault), firewall, macOS version, Gatekeeper, SIP, guest account, automatic login,
remote login, automatic updates and screen lock. Each asks for a notification when a host fails it; those
are off until there is an address to send them to.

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
