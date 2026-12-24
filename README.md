# Porthole

A lightweight native macOS `WKWebView` app for inspecting local web servers.

## Usage

```bash
mise run install   # build and install /Applications/Porthole.app
mise run run       # install and relaunch Porthole.app
```

From the CLI:

```bash
open -na Porthole --args 5174
```

## Shortcuts

- `Cmd+P` — Searchable port picker
- `Cmd+L` — Open URL or port
- `Cmd+Shift+L` — Start page (`porthole://start`)
- `Cmd+N` / `Cmd+W` — New / close window
- `Cmd+R` / `Cmd+Shift+R` — Reload / hard reload
- `Cmd+[` / `Cmd+]` — Back / forward
- `Cmd+=` / `Cmd+-` / `Cmd+0` — Zoom in / out / reset
- `Cmd+Shift+E` — Switch browser engine (WebKit / opt-in Chromium)
