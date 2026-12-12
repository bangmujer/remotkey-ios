#!/bin/bash
# RemoteKey web relay — deploy di VPS (sekali jalan, idempotent).
#
# Folder TERPISAH dari CamMonitor: /opt/remotekey-relay, service
# systemd "remotekey-relay", path /rk/ di domain yang sama.
# /opt/cam-monitor dan location /cam/ TIDAK disentuh.
#
# Cara pakai (di VPS, sebagai root):
#   curl -fsSL https://raw.githubusercontent.com/bangmujer/remotkey-ios/main/relay/deploy.sh | bash
set -e

DEST=/opt/remotekey-relay
PORT=3200
DOMAIN=mjr-dev.my.id

echo "== RemoteKey relay deploy =="
mkdir -p "$DEST/public"

# Ambil source relay terbaru dari repo (tarball main).
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
curl -fsSL https://codeload.github.com/bangmujer/remotkey-ios/tar.gz/refs/heads/main \
  -o "$TMP/repo.tar.gz"
tar -xzf "$TMP/repo.tar.gz" -C "$TMP"
SRC="$(echo "$TMP"/*/relay)"
cp "$SRC/server.js" "$SRC/package.json" "$DEST/"
cp "$SRC/public/index.html" "$DEST/public/"
echo "[ok] source relay terpasang di $DEST"

cd "$DEST"
if [ ! -d node_modules/ws ]; then
  npm install --production --no-audit --no-fund >/dev/null
  echo "[ok] dependency (ws) terpasang"
fi

# Service systemd sendiri.
cat > /etc/systemd/system/remotekey-relay.service <<EOF
[Unit]
Description=RemoteKey Web Relay
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$DEST
ExecStart=/usr/bin/node server.js
Restart=always
Environment=PORT=$PORT

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable remotekey-relay >/dev/null
systemctl restart remotekey-relay
echo "[ok] service remotekey-relay jalan (port $PORT)"

# nginx: tambah location /rk/ ke server block domain (backup dulu,
# location /cam/ tidak diubah). Lewati kalau sudah ada.
SITE=""
for f in /etc/nginx/sites-enabled/*; do
  if grep -q "$DOMAIN" "$f" 2>/dev/null; then SITE="$f"; break; fi
done
if [ -z "$SITE" ]; then
  echo "[gagal] server block $DOMAIN tidak ketemu di sites-enabled"
  exit 1
fi
# Ikuti symlink ke file aslinya supaya edit-nya permanen.
SITE_REAL="$(readlink -f "$SITE")"
if grep -q "location /rk/" "$SITE_REAL"; then
  echo "[ok] location /rk/ sudah ada di nginx"
else
  cp "$SITE_REAL" "$SITE_REAL.bak-remotekey"
  python3 - "$SITE_REAL" "$PORT" <<'PYEOF'
import sys
path, port = sys.argv[1], sys.argv[2]
text = open(path).read()
block = (
    "\n    location /rk/ {\n"
    f"        proxy_pass http://127.0.0.1:{port};\n"
    "        proxy_http_version 1.1;\n"
    "        proxy_set_header Upgrade $http_upgrade;\n"
    "        proxy_set_header Connection \"upgrade\";\n"
    "        proxy_set_header Host $host;\n"
    "        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;\n"
    "        proxy_set_header X-Forwarded-Proto $scheme;\n"
    "    }\n"
)
# Sisipkan sebelum kurung tutup terakhir server block.
idx = text.rstrip().rfind("}")
if idx < 0:
    sys.exit("server block tidak ketemu")
open(path, "w").write(text[:idx] + block + text[idx:])
print("[ok] location /rk/ ditambahkan ke", path)
PYEOF
  nginx -t
  systemctl reload nginx
  echo "[ok] nginx reload"
fi

sleep 2
if curl -fsS "http://127.0.0.1:$PORT/rk/api/status" >/dev/null; then
  echo "[ok] relay menjawab di 127.0.0.1:$PORT"
else
  echo "[gagal] relay tidak menjawab — cek: journalctl -u remotekey-relay -n 30"
  exit 1
fi

echo ""
echo "Selesai. Buka https://$DOMAIN/rk/"
echo "Belum login = read-only (lihat layar). Login = kontrol penuh."
if [ -f "$DEST/CREDENTIALS.txt" ]; then
  echo ""
  cat "$DEST/CREDENTIALS.txt"
fi
