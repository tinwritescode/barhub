#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATE_DIR="$HOME/.local/state/barhub"
CONFIG_DIR="$HOME/.config/barhub"
BIN_DIR="$HOME/.local/bin"
APP_DIR="$STATE_DIR/BarHub.app"
PLIST="$HOME/Library/LaunchAgents/com.tinwritescode.barhub.plist"
DOMAIN="gui/$(id -u)"

echo "Building BarHub (release)..."
swift build --package-path "$ROOT" -c release

BUILD_BIN="$ROOT/.build/release"
mkdir -p "$STATE_DIR/widgets" "$CONFIG_DIR" "$BIN_DIR" "$APP_DIR/Contents/MacOS"

cp "$BUILD_BIN/barhub-cli" "$BIN_DIR/barhub"
chmod +x "$BIN_DIR/barhub"

cp "$BUILD_BIN/BarHub" "$APP_DIR/Contents/MacOS/BarHub"
chmod +x "$APP_DIR/Contents/MacOS/BarHub"

cat > "$APP_DIR/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>BarHub</string>
  <key>CFBundleIdentifier</key>
  <string>com.tinwritescode.barhub</string>
  <key>CFBundleName</key>
  <string>BarHub</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

# Install default plugin script copy
PLUGIN_DIR="$STATE_DIR/plugins"
mkdir -p "$PLUGIN_DIR"
cp "$ROOT/plugins/local-dev-ports.py" "$PLUGIN_DIR/local-dev-ports.py"
chmod +x "$PLUGIN_DIR/local-dev-ports.py"

if [ ! -f "$CONFIG_DIR/config.json" ]; then
  cat > "$CONFIG_DIR/config.json" <<EOF
{
  "port": 47821,
  "plugins": [
    {
      "id": "local-dev-ports",
      "command": ["/usr/bin/env", "python3", "$PLUGIN_DIR/local-dev-ports.py"],
      "intervalSeconds": 15,
      "timeoutSeconds": 8
    }
  ]
}
EOF
fi

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.tinwritescode.barhub</string>
  <key>ProgramArguments</key>
  <array>
    <string>$APP_DIR/Contents/MacOS/BarHub</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PATH</key>
    <string>$PATH</string>
  </dict>
  <key>StandardOutPath</key>
  <string>$STATE_DIR/barhub.log</string>
  <key>StandardErrorPath</key>
  <string>$STATE_DIR/barhub.log</string>
</dict>
</plist>
EOF

launchctl bootout "$DOMAIN" "$PLIST" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"

echo "Installed BarHub!"
echo "  App:     $APP_DIR"
echo "  CLI:     $BIN_DIR/barhub"
echo "  Widgets: $STATE_DIR/widgets"
echo "  Config:  $CONFIG_DIR/config.json"
echo "  Hotkey:  Cmd+Shift+B"
