#!/bin/bash
# deploy-dotfiles.sh — Deploy shell, SSH and development tool configuration.
# Runs as root via Fleet; writes files as the console user.

set -euo pipefail

# Fleet starts scripts in a folder only root can read, and brew refuses to run
# from a folder the user cannot read.
cd /

CONSOLE_USER=$(stat -f "%Su" /dev/console)
if [[ "$CONSOLE_USER" == "root" || -z "$CONSOLE_USER" ]]; then
  echo "No console user logged in, skipping."
  exit 0
fi

CONSOLE_USER_HOME=$(dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory | awk '{print $2}')

# Writes a file only when it does not exist yet, so a file the user already has
# is never replaced.
deploy_file() {
  local dest="$1"
  local content="$2"
  local mode="${3:-}"
  local dir
  dir=$(dirname "$dest")

  if [[ -e "$dest" || -L "$dest" ]]; then
    echo "  $dest already exists, skipping."
    return 0
  fi

  sudo -H -u "$CONSOLE_USER" mkdir -p "$dir"
  printf '%s' "$content" | sudo -H -u "$CONSOLE_USER" tee "$dest" >/dev/null
  if [[ -n "$mode" ]]; then
    sudo -H -u "$CONSOLE_USER" chmod "$mode" "$dest"
  fi
  echo "  Deployed $dest"
}

echo "Deploying dotfiles for $CONSOLE_USER..."

# ~/.ssh/config
deploy_file "$CONSOLE_USER_HOME/.ssh/config" 'Host *
  UseKeychain yes
' 600

# .editorconfig
deploy_file "$CONSOLE_USER_HOME/.editorconfig" 'root = true

[*]
indent_style = space
indent_size = 2
end_of_line = lf
charset = utf-8
trim_trailing_whitespace = true
insert_final_newline = true
'

# .gitconfig — basic settings (user must set name/email themselves)
# Only deploy if no .gitconfig exists yet
if [[ ! -f "$CONSOLE_USER_HOME/.gitconfig" ]]; then
  deploy_file "$CONSOLE_USER_HOME/.gitconfig" '[core]
  editor = code --wait
  autocrlf = input
[init]
  defaultBranch = main
[pull]
  rebase = true
[push]
  autoSetupRemote = true
[rerere]
  enabled = true
'
  echo "  ⚠️ Set git user.name and user.email manually."
else
  echo "  .gitconfig already exists, skipping."
fi

# Starship prompt config
deploy_file "$CONSOLE_USER_HOME/.config/starship.toml" '# Starship prompt — https://starship.rs
[character]
success_symbol = "[❯](bold green)"
error_symbol = "[❯](bold red)"

[kubernetes]
disabled = false
'

echo "Dotfiles deployment complete."
