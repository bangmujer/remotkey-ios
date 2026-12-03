#!/bin/bash
# RemoteKey server — one-liner installer (macOS).
# Jalankan di Mac (Terminal):
#   curl -fsSL https://raw.githubusercontent.com/bangmujer/remotkey-ios/main/server/bootstrap.sh | bash
# Yang dilakukan: download 4 file server dari GitHub ke
# ~/remote-keyboard/server, lalu jalankan install.sh — pasang pyobjc,
# pasang LaunchAgent auto-start, jalankan server. Setelah ini, buka
# app di iPhone = langsung jalan, tanpa ketik apa-apa lagi.
set -e
DIR="$HOME/remote-keyboard/server"
mkdir -p "$DIR"
cd "$DIR"
BASE="https://raw.githubusercontent.com/bangmujer/remotkey-ios/main/server"
for f in remote_key_server.py install.sh requirements.txt com.remotekey.server.plist; do
  echo "Download $f..."
  curl -fsSL -o "$f" "$BASE/$f"
done
chmod +x install.sh
bash install.sh
