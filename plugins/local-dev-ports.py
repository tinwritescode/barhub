#!/usr/bin/env python3
"""BarHub pull plugin: list local TCP dev servers listening on this Mac."""
from datetime import datetime, timezone
import json
import os
import re
import subprocess
import sys

IGNORE_PROCS = {
    "ControlCe", "rapportd", "AirPlayXP", "mDNSRespo", "sharingd",
    "identitys", "mysqld", "launchd", "WindowSer", "loginwind",
    "BarHub", "RayCast", "Raycast", "Adobe", "Creative",
}
INTERESTING_PORTS = {3000, 3001, 3101, 4000, 4200, 5000, 5173, 5432, 6379, 8000, 8080, 8081, 8200, 8787, 9000}


def listen_ports():
    out = subprocess.run(
        ["/usr/sbin/lsof", "-iTCP", "-sTCP:LISTEN", "-P", "-n"],
        capture_output=True, text=True, timeout=5,
    )
    if out.returncode != 0:
        return []
    seen = {}
    for line in out.stdout.splitlines()[1:]:
        parts = line.split()
        if len(parts) < 9:
            continue
        proc, pid, name = parts[0], parts[1], parts[8]
        if proc in IGNORE_PROCS:
            continue
        m = re.search(r":(\d+)$", name)
        if not m:
            continue
        port = int(m.group(1))
        # Skip ephemeral high ports unless from common dev runtimes
        if port >= 49152 and proc.lower() not in {"node", "bun", "python3", "python", "ruby", "go", "cargo", "deno", "t3"}:
            continue
        seen.setdefault(port, (proc, pid, name))
    return sorted(seen.items())


def main():
    ports = listen_ports()
    items = []
    for port, (proc, pid, addr) in ports[:10]:
        local_only = "127.0.0.1" in addr or "[::1]" in addr or "localhost" in addr
        items.append({
            "id": f"port-{port}",
            "title": f":{port}  {proc}",
            "subtitle": f"pid {pid} · {'localhost' if local_only else 'all interfaces'}",
            "badge": "dev" if port in INTERESTING_PORTS else "tcp",
            "status": "ok",
            "url": f"http://127.0.0.1:{port}",
        })

    payload = {
        "id": "local-dev-ports",
        "title": "Local Dev Servers",
        "subtitle": f"{len(ports)} listening port(s)",
        "icon": "network",
        "status": "ok" if ports else "paused",
        "badge": str(len(ports)) if ports else None,
        "priority": 5,
        "summary": "Click any port to open in browser." if ports else "No local dev servers listening.",
        "updatedAt": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        "ttlSeconds": 60,
        "items": items,
    }
    json.dump(payload, sys.stdout)


if __name__ == "__main__":
    main()
