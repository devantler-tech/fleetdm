#!/bin/bash
# bootstrap-homebrew.sh — Install Homebrew and Rosetta 2 if missing.
# Designed to run as a Fleet script on macOS devices.

set -euo pipefail

# Homebrew's signed installer package, pinned to one release and checked against
# its published checksum before it runs. Change the version and checksum together.
HOMEBREW_VERSION="7.0.21"
HOMEBREW_PKG_SHA256="e202a560faad3b2e81c734789dccdfd7bd60f511eff15861d9e9c4464cce773b"
HOMEBREW_PKG_URL="https://github.com/Homebrew/brew/releases/download/${HOMEBREW_VERSION}/Homebrew.pkg"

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

# Fleet starts scripts in a folder only root can read, and brew refuses to run
# from a folder the user cannot read.
cd /

# Check if Homebrew is already installed for the console user
if sudo -H -u "$CONSOLE_USER" /opt/homebrew/bin/brew --version &>/dev/null ||
  sudo -H -u "$CONSOLE_USER" /usr/local/bin/brew --version &>/dev/null; then
  echo "Homebrew is already installed for $CONSOLE_USER."
  exit 0
fi

# The installer package supports Apple Silicon only. It needs no password
# prompt, which the shell installer does when it is run for another user.
if [[ "$(uname -m)" != "arm64" ]]; then
  echo "Homebrew's installer package supports Apple Silicon only. Install Homebrew by hand on this Mac." >&2
  exit 1
fi

echo "Installing Homebrew ${HOMEBREW_VERSION} for $CONSOLE_USER..."
WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
PKG="$WORK_DIR/Homebrew.pkg"

curl -fsSL --proto '=https' --tlsv1.2 -o "$PKG" "$HOMEBREW_PKG_URL"
ACTUAL_SHA256=$(/usr/bin/shasum -a 256 "$PKG" | awk '{print $1}')
if [[ "$ACTUAL_SHA256" != "$HOMEBREW_PKG_SHA256" ]]; then
  echo "The Homebrew installer does not match its pinned checksum. Nothing was installed." >&2
  exit 1
fi

# Tell the installer which user owns Homebrew. It reads this file only when it
# is a root-owned regular file with mode 0600 and no access control list.
PKG_USER_PLIST=/var/tmp/.homebrew_pkg_user.plist
rm -f "$PKG_USER_PLIST"
/usr/bin/defaults write /var/tmp/.homebrew_pkg_user HOMEBREW_PKG_USER "$CONSOLE_USER"
chown root:wheel "$PKG_USER_PLIST"
chmod 600 "$PKG_USER_PLIST"
chmod -N "$PKG_USER_PLIST"

/usr/sbin/installer -pkg "$PKG" -target /
rm -f "$PKG_USER_PLIST"

# Add Homebrew to PATH in .zprofile
ZPROFILE="$CONSOLE_USER_HOME/.zprofile"
if ! grep -q '/opt/homebrew/bin/brew' "$ZPROFILE" 2>/dev/null; then
  sudo -H -u "$CONSOLE_USER" tee -a "$ZPROFILE" >/dev/null <<'SHELL_PROFILE'
eval "$(/opt/homebrew/bin/brew shellenv)"
SHELL_PROFILE
fi

echo "Homebrew installed successfully."
