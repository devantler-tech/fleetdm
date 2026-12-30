#!/bin/bash
# install-vscode-extensions.sh — Install VS Code extensions.
# Runs as root via Fleet; delegates to the console user.

set -euo pipefail

# Fleet starts scripts in a folder only root can read, and brew refuses to run
# from a folder the user cannot read.
cd /

CONSOLE_USER=$(stat -f "%Su" /dev/console)
if [[ "$CONSOLE_USER" == "root" || -z "$CONSOLE_USER" ]]; then
  echo "No console user logged in, skipping."
  exit 0
fi

# Determine code binary — prefer Insiders, fall back to stable
if [[ -x "/Applications/Visual Studio Code - Insiders.app/Contents/Resources/app/bin/code" ]]; then
  CODE="/Applications/Visual Studio Code - Insiders.app/Contents/Resources/app/bin/code"
elif [[ -x "/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code" ]]; then
  CODE="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"
elif command -v code-insiders &>/dev/null; then
  CODE="code-insiders"
elif command -v code &>/dev/null; then
  CODE="code"
else
  echo "VS Code not found. Install it first." >&2
  exit 1
fi

EXTENSIONS=(
  aaron-bond.better-comments
  antfu.file-nesting
  bierner.github-markdown-preview
  bierner.markdown-checkbox
  bierner.markdown-emoji
  bierner.markdown-footnotes
  bierner.markdown-mermaid
  bierner.markdown-preview-github-styles
  bierner.markdown-yaml-preamble
  brandonfowler.github-releases
  davidanson.vscode-markdownlint
  dbaeumer.vscode-eslint
  devantler-tech.ksail-vscode
  docker.docker
  editorconfig.editorconfig
  github.codespaces
  github.copilot-chat
  github.remotehub
  github.vscode-github-actions
  github.vscode-pull-request-github
  golang.go
  hashicorp.hcl
  hashicorp.terraform
  hediet.vscode-drawio
  josefpihrt-vscode.roslynator
  m4ns0ur.base64
  marp-team.marp-vscode
  ms-azuretools.vscode-containers
  ms-azuretools.vscode-docker
  ms-dotnettools.csdevkit
  ms-dotnettools.csharp
  ms-dotnettools.vscode-dotnet-runtime
  ms-kubernetes-tools.vscode-kubernetes-tools
  ms-vscode-remote.remote-ssh
  ms-vscode-remote.remote-ssh-edit
  ms-vscode-remote.vscode-remote-extensionpack
  ms-vscode.remote-explorer
  ms-vscode.remote-repositories
  ms-vsliveshare.vsliveshare
  naumovs.color-highlight
  pflannery.vscode-versionlens
  pomdtr.excalidraw-editor
  redhat.vscode-xml
  redhat.vscode-yaml
  signageos.signageos-vscode-sops
  streetsidesoftware.code-spell-checker
  timonwong.shellcheck
  tomoki1207.pdf
  tumido.crd-snippets
  yzane.markdown-pdf
  yzhang.markdown-all-in-one
  zizmor.zizmor-vscode
)

echo "Installing VS Code extensions for $CONSOLE_USER..."
FAILED=0
for ext in "${EXTENSIONS[@]}"; do
  if ! sudo -H -u "$CONSOLE_USER" "$CODE" --install-extension "$ext" --force; then
    echo "  ⚠️ Failed to install $ext" >&2
    FAILED=$((FAILED + 1))
  fi
done

if ((FAILED > 0)); then
  echo "$FAILED VS Code extensions failed to install." >&2
  exit 1
fi

echo "VS Code extensions installation complete."
