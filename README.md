# BarHub

**One macOS menu bar icon. One clean popover. Open API for all your developer tools, daemons, and AI agents.**

Too many background scripts, agents, and dev utilities spawn their own menu bar icons until the Apple menu bar runs out of room. **BarHub** consolidates them into a single native SwiftUI menu bar hub with a simple, language-agnostic Open API.

## Features

- **One icon on the menu bar** — aggregates status across all widgets (`ok`, `running`, `warning`, `error`, `stale`, `paused`) with an attention counter badge.
- **Native SwiftUI Popover (`⌘⇧B`)** — search/filter widgets & items, collapsible cards, clickable links, inline action buttons with loading feedback, and persistent zoom (`⌃+` / `⌃-` / `⌃0` or `⌘+` / `⌘-` / `⌘0`, saved to `~/.local/state/barhub/prefs.json`).
- **Three ways to integrate (Open API v1):**
  1. **Atomic JSON file drop** — write `~/.local/state/barhub/widgets/<id>.json` (watched in realtime, survives restarts).
  2. **Localhost HTTP API** — `PUT/GET/DELETE http://127.0.0.1:47821/v1/widgets/<id>` + `GET /v1/health` (loopback-only).
  3. **Pull plugins** — configure periodic scripts in `~/.config/barhub/config.json` that emit widget JSON to stdout.
- **Zero external dependencies** — pure Swift + SwiftUI + AppKit + `Network.framework` (macOS 14+).

## Install

```bash
./scripts/install.sh
```

This compiles release binaries, installs `barhub` CLI to `~/.local/bin/barhub`, bundles `BarHub.app` (`LSUIElement = true`) into `~/.local/state/barhub/BarHub.app`, enables the LaunchAgent `com.tinwritescode.barhub`, and registers the bundled `local-dev-ports` example plugin.

To stop & unload:

```bash
./scripts/uninstall.sh
```

## Open API

Full JSON Schema: [`docs/widget-schema.json`](docs/widget-schema.json).

### 1. Push via HTTP (`curl`)

```bash
curl -X PUT http://127.0.0.1:47821/v1/widgets/ci-watch \
  -H 'Content-Type: application/json' \
  -d '{
    "id": "ci-watch",
    "title": "CI Watcher",
    "subtitle": "2 active workflows",
    "icon": "checkmark.seal",
    "status": "running",
    "badge": "2",
    "summary": "Waiting on lint and unit tests.",
    "ttlSeconds": 300,
    "items": [
      {
        "title": "acme/web #412",
        "subtitle": "unit tests running",
        "badge": "CI",
        "status": "running",
        "url": "https://github.com/acme/web/pull/412"
      }
    ],
    "actions": [
      {
        "label": "Open Actions",
        "icon": "safari",
        "kind": "open_url",
        "url": "https://github.com/acme/web/actions"
      }
    ]
  }'
```

### 2. Push via CLI or JSON File

```bash
barhub push my-tool ./widget.json
barhub list
barhub status
barhub remove my-tool
```

Or write `~/.local/state/barhub/widgets/<id>.json` atomically (`tmp` + `os.replace`) from any language.

### 3. Pull Plugins (`~/.config/barhub/config.json`)

```json
{
  "port": 47821,
  "plugins": [
    {
      "id": "local-dev-ports",
      "command": ["/usr/bin/env", "python3", "/Users/you/.local/state/barhub/plugins/local-dev-ports.py"],
      "intervalSeconds": 15,
      "timeoutSeconds": 8
    }
  ]
}
```

### Action Types

| `kind` | Fields | Behavior |
| --- | --- | --- |
| `open_url` | `url` (`http://` or `https://`) | Opens URL in default browser |
| `open_path` | `path` | Opens file or folder in macOS |
| `command` | `command` (`string[]`), optional `cwd` | Executes argv directly (no shell) |
| `http_post` | `url`, optional `body` | Sends an HTTP POST request |

## Development

```bash
swift test
swift build
```
