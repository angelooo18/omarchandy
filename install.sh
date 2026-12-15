#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

echo "==> Checking Handy backend (handy-bin)..."
if ! command -v handy >/dev/null 2>&1; then
  if command -v omarchy >/dev/null 2>&1; then
    omarchy pkg aur add handy-bin
  elif command -v yay >/dev/null 2>&1; then
    yay -S --needed handy-bin
  else
    echo "Please install handy-bin (AUR) first: https://handy.computer/" >&2
    exit 1
  fi
fi

echo "==> Building and installing Omarchandy desktop app..."
"$ROOT_DIR/bin/build"
cmake --install "$ROOT_DIR/build" --prefix "$HOME/.local"

echo "==> Installing helper scripts and Omarchy dictation adapter..."
install -d "$HOME/.local/bin"
for script in "$ROOT_DIR"/scripts/*; do
  [[ -f "$script" ]] && install -m 0755 "$script" "$HOME/.local/bin/"
done

echo "==> Hiding Handy's native launcher entry..."
install -d "$DATA_HOME/applications"
install -m 0644 "$ROOT_DIR/config/Handy.desktop" "$DATA_HOME/applications/Handy.desktop"

echo "==> Writing default Omarchandy UI config (preserving existing)..."
install -d "$CONFIG_HOME/omarchandy"
if [[ ! -f "$CONFIG_HOME/omarchandy/config.json" ]]; then
  install -m 0644 "$ROOT_DIR/config/config.json" "$CONFIG_HOME/omarchandy/config.json"
fi

echo "==> Installing and starting headless Handy systemd user service..."
install -d "$CONFIG_HOME/systemd/user"
install -m 0644 "$ROOT_DIR/systemd/omarchandy-handy.service" "$CONFIG_HOME/systemd/user/omarchandy-handy.service"
"$HOME/.local/bin/omarchandy-prepare-handy"
systemctl --user daemon-reload
systemctl --user enable --now omarchandy-handy.service

echo "==> Installing Omarchy shell plugin (bar widget and floating recording pill)..."
install -d "$CONFIG_HOME/omarchy/plugins"
rm -rf "$CONFIG_HOME/omarchy/plugins/omarchandy-panel"
cp -r "$ROOT_DIR/plugin/omarchandy-panel" "$CONFIG_HOME/omarchy/plugins/omarchandy-panel"
if command -v omarchy >/dev/null 2>&1; then
  omarchy bar put omarchandy.panel --section right || true
  # Restart the Omarchy shell so Qt's QML component cache drops any previous
  # version of Service.qml / BarWidget.qml immediately.
  omarchy restart shell || true
fi

echo "==> Activating Omarchandy as Omarchy's default dictation backend..."
if command -v omarchy-dictation-use >/dev/null 2>&1; then
  omarchy-dictation-use omarchandy
fi
if command -v omarchy-restart-hyprctl >/dev/null 2>&1; then
  omarchy-restart-hyprctl || true
fi

echo ""
echo "Omarchandy is installed and active!"
echo "  - Hold Right Alt: push-to-talk dictation"
echo "  - Alt + Space:    toggle hands-free dictation"
echo "  - Escape:         cancel recording"
echo "  - Super + Space:  launch Omarchandy to download a local model"
