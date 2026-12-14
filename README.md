# Omarchandy

![Omarchandy](docs/screenshot.png)

A local, offline voice-to-text dictation suite for [Omarchy](https://omarchy.org/) powered by the open-source [Handy](https://handy.computer/) speech engine. It pairs a native Qt Quick desktop app with an Omarchy shell plugin and dictation adapter — delivering a Superwhisper-style experience (live waveform recording pill, active-window edge glow, bar controls, and native Hyprland shortcuts) while keeping Handy's own GUI completely hidden.

## Architecture (Omarchy Conventions)

Following Omarchy's separation between desktop apps, shell plugins, and dictation backends (the same model used by Superwhisper on Omarchy), Omarchandy is composed of three focused parts:

1. **Desktop App (`omarchandy`)** — Native C++17 / Qt Quick app following Omarchy's live theme (`colors.toml`), Hyprland corner radius, keyboard-first navigation, and display language (`en`, `es`, `da`).
   - **General**: Background engine controls, detected GPU/CPU devices, recording pill & edge glow settings, microphone selector, paste method, audio feedback, filler-word removal, and VAD.
   - **Models**: Browse Handy's offline model catalog (Parakeet, Cohere Transcribe 2, Nemotron Streaming, Canary, Whisper), download with progress, switch active model, and configure acceleration & unload timeout.
   - **Vocabulary**: Spoken language selection, English translation toggle, custom vocabulary list, and correction sensitivity.
   - **History**: Searchable SQLite history browser for Handy's `history.db` with clipboard copy and audio playback.
   - **Shortcuts**: Live Omarchy dictation integration status and keybinding reference.
2. **Omarchy Shell Plugin (`omarchandy.panel`)** — Quickshell `service` + `bar-widget` plugin installed under `~/.config/omarchy/plugins/omarchandy-panel/`:
   - **Bar Widget + Popup**: Live dictation status, active model readout, quick language switcher (`Auto / ES / EN`), pill & edge glow toggles, one-click copy of the last transcript, and quick launch to settings.
   - **Floating Recording Pill**: Click-through Wayland layer-shell overlay with a 12-bar live PipeWire waveform, elapsed timer, and *Transcribing...* indicator (0% CPU when idle).
   - **Active Window Edge Glow**: Click-through translucent accent halo around the focused Hyprland window while dictating.
3. **Dictation Backend Adapter (`omarchy-dictation-omarchandy`)** — Integrates directly with Omarchy's built-in `omarchy-dictation` dispatcher and `omarchy-clipboard-paste-text --universal`, driven by a headless systemd user service (`omarchandy-handy.service` running `handy --start-hidden --no-tray`).

## Quick Install

Requires Arch Linux / Omarchy with Qt6 (`base-devel cmake qt6-base qt6-declarative qt6-svg qt6-wayland ffmpeg wtype wl-clipboard`) and `handy-bin` (installed automatically from AUR if missing):

```bash
git clone https://github.com/angelooo18/omarchandy.git
cd omarchandy
./install.sh
```

To uninstall cleanly (preserving your downloaded models and history in `~/.local/share/com.pais.handy`):

```bash
./uninstall.sh
```

## Shortcuts

### Global Dictation (Hyprland / Omarchy)

| Shortcut | Action |
| --- | --- |
| `Right Alt` (hold) | Push-to-talk dictation (release to transcribe and paste) |
| `Alt + Space` | Toggle hands-free dictation on or off |
| `Escape` (while recording) | Cancel active recording without pasting |

### Inside Omarchandy Window

| Shortcut | Action |
| --- | --- |
| `1` – `5` | Switch section (General, Models, Vocabulary, History, Shortcuts) |
| `Space` | Start or stop dictation |
| `R` | Refresh status, models, devices, and history |
| `?` | Show keyboard shortcuts overlay |
| `Q` / `Ctrl + Q` | Quit Omarchandy |

## Development & Testing

```bash
bin/build
bin/test
omarchy plugin validate plugin/omarchandy-panel
```
