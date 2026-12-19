#!/bin/bash
# install-cli-tools.sh — Install CLI tools via Homebrew.
# Runs as root via Fleet; delegates to the console user for brew commands.

set -euo pipefail

CONSOLE_USER=$(stat -f "%Su" /dev/console)
if [[ "$CONSOLE_USER" == "root" || -z "$CONSOLE_USER" ]]; then
  echo "No console user logged in, skipping."
  exit 0
fi

# Determine brew path
if [[ -x /opt/homebrew/bin/brew ]]; then
  BREW=/opt/homebrew/bin/brew
elif [[ -x /usr/local/bin/brew ]]; then
  BREW=/usr/local/bin/brew
else
  echo "Homebrew not found. Run bootstrap-homebrew.sh first."
  exit 1
fi

# CLI tools from the devantler Brewfile (formulae only, no casks — those are
# handled by Fleet-maintained apps).
FORMULAE=(
  act
  actionlint
  awscli
  bat
  cilium-cli
  cmake
  cspell
  gci
  gh
  git
  git-lfs
  gnupg
  go
  gofumpt
  golangci-lint
  gopls
  goreleaser
  gotests
  graphviz
  hcloud
  helm
  kind
  kubelogin
  kubernetes-cli
  lychee
  mackup
  markdownlint-cli
  mas
  mkcert
  mockery
  pandoc
  pinentry-mac
  pre-commit
  prettier
  ripgrep
  shellcheck
  sops
  starship
  tenv
  tree
  typescript
  uv
  yamllint
  yq
  zizmor
)

# Add taps first
TAPS=(
  devantler-tech/tap
  fluxcd/tap
  hashicorp/tap
  oven-sh/bun
  siderolabs/tap
)

echo "Adding Homebrew taps..."
for tap in "${TAPS[@]}"; do
  sudo -u "$CONSOLE_USER" "$BREW" tap "$tap" 2>/dev/null || true
done

# Additional tap-specific formulae
TAP_FORMULAE=(
  fluxcd/tap/flux
  hashicorp/tap/packer
  oven-sh/bun/bun
  siderolabs/tap/talosctl
)

echo "Installing CLI tools..."
for formula in "${FORMULAE[@]}" "${TAP_FORMULAE[@]}"; do
  if ! sudo -u "$CONSOLE_USER" "$BREW" list "$formula" &>/dev/null; then
    echo "  Installing $formula..."
    sudo -u "$CONSOLE_USER" "$BREW" install "$formula" || echo "  ⚠️ Failed to install $formula"
  fi
done

echo "CLI tools installation complete."
