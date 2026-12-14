#!/bin/bash
set -euo pipefail

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

echo "==> Stopping and disabling headless Handy service..."
systemctl --user disable --now omarchandy-handy.service 2>/dev/null || true
rm -f "$CONFIG_HOME/systemd/user/omarchandy-handy.service"
systemctl --user daemon-reload

echo "==> Removing Omarchy shell plugin..."
if command -v omarchy >/dev/null 2>&1; then
  omarchy bar remove omarchandy.panel 2>/dev/null || true
fi
rm -rf "$CONFIG_HOME/omarchy/plugins/omarchandy-panel"
if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell -q shell rescanPlugins || true
fi

echo "==> Removing Omarchandy binary, desktop files, and helper scripts..."
rm -f "$HOME/.local/bin/omarchandy" \
      "$HOME/.local/bin/omarchandy-prepare-handy" \
      "$HOME/.local/bin/omarchandy-paste" \
      "$HOME/.local/bin/omarchandy-ctl" \
      "$HOME/.local/bin/omarchy-dictation-omarchandy" \
      "$HOME/.local/bin/omarchandy-audio-levels" \
      "$HOME/.local/bin/omarchandy-set-pref" \
      "$DATA_HOME/applications/omarchandy.desktop" \
      "$DATA_HOME/applications/Handy.desktop" \
      "$DATA_HOME/icons/hicolor/scalable/apps/omarchandy.svg"

dictation_default="$CONFIG_HOME/omarchy/defaults/dictation"
if [[ -f "$dictation_default" && "$(< "$dictation_default")" == "omarchandy" ]]; then
  rm -f "$dictation_default"
fi

if command -v omarchy-restart-hyprctl >/dev/null 2>&1; then
  omarchy-restart-hyprctl || true
fi

echo "Omarchandy removed. Your downloaded Handy models and history in ~/.local/share/com.pais.handy were preserved."
