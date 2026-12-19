#!/bin/bash
# bootstrap-homebrew.sh — Install Homebrew and Rosetta 2 if missing.
# Designed to run as a Fleet script on macOS devices.

set -euo pipefail

# Install Rosetta 2 on Apple Silicon
if [[ "$(uname -m)" == "arm64" ]]; then
  if ! /usr/bin/pgrep -q oahd; then
    echo "Installing Rosetta 2..."
    /usr/sbin/softwareupdate --install-rosetta --agree-to-license
  else
    echo "Rosetta 2 is already installed."
  fi
fi

# Determine the logged-in console user (Fleet scripts run as root)
CONSOLE_USER=$(stat -f "%Su" /dev/console)
if [[ "$CONSOLE_USER" == "root" || -z "$CONSOLE_USER" ]]; then
  echo "No console user logged in, skipping Homebrew install."
  exit 0
fi

CONSOLE_USER_HOME=$(dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory | awk '{print $2}')

# Check if Homebrew is already installed for the console user
if sudo -u "$CONSOLE_USER" /opt/homebrew/bin/brew --version &>/dev/null ||
  sudo -u "$CONSOLE_USER" /usr/local/bin/brew --version &>/dev/null; then
  echo "Homebrew is already installed for $CONSOLE_USER."
  exit 0
fi

echo "Installing Homebrew for $CONSOLE_USER..."
sudo -u "$CONSOLE_USER" /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" </dev/null

# Add Homebrew to PATH in .zprofile if on Apple Silicon
if [[ "$(uname -m)" == "arm64" ]]; then
  ZPROFILE="$CONSOLE_USER_HOME/.zprofile"
  if ! grep -q '/opt/homebrew/bin/brew' "$ZPROFILE" 2>/dev/null; then
    sudo -u "$CONSOLE_USER" tee -a "$ZPROFILE" >/dev/null <<'SHELL_PROFILE'
eval "$(/opt/homebrew/bin/brew shellenv)"
SHELL_PROFILE
  fi
fi

echo "Homebrew installed successfully."
