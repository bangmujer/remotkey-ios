'use strict';
/*
 * RemoteKey web relay (v1.11.0) — SEPARATE from CamMonitor.
 *
 * Lives in its own folder (/opt/remotekey-relay), its own systemd
 * service, its own URL path (/rk/ on the same domain). The Mac
 * server dials OUT to this relay over WSS and bridges the relay to
 * its local protocol socket, so no port forwarding is needed and
 * NAT / mesh WiFi do not matter.
 *
 * Access model (the owner's explicit choice):
 *   - NOT logged in  -> READ-ONLY. You can watch the Mac screen,
 *     nothing else. Every control message from an unauthenticated
 *     web client is dropped HERE, in the relay — not merely hidden
 *     in the page.
 *   - Logged in      -> full control (trackpad, keyboard, screen
 *     clicks, shortcuts, text clipboard), same JSON protocol as
 *     the iPhone app (see ../PROTOCOL.md).
 *
 * First run generates the web password + the Mac token, prints
 * them once, and stores only hashes in config.json (the plain
 * values also land in CREDENTIALS.txt, mode 600, so the owner can
 * read them on the VPS after deploying).
 */
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { WebSocketServer } = require('ws');

const PORT = parseInt(process.env.PORT || '3200', 10);
const PREFIX = '/rk';
const DIR = __dirname;
const CONFIG_PATH = path.join(DIR, 'config.json');
const CREDS_PATH = path.join(DIR, 'CREDENTIALS.txt');
const LOG_PATH = path.join(DIR, 'server.log');
const INDEX_PATH = path.join(DIR, 'public', 'index.html');
const SESSION_MS = 12 * 60 * 60 * 1000;

function log(msg) {
  const line = `${new Date().toISOString()} ${msg}\n`;
  process.stdout.write(line);
  try { fs.appendFileSync(LOG_PATH, line); } catch (_) { /* ignore */ }
}

// --- credentials ---------------------------------------------------
function scryptHash(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(password, salt, 64).toString('hex');
  return `${salt}:${hash}`;
}
function scryptVerify(password, stored) {
  const [salt, hash] = String(stored || '').split(':');
  if (!salt || !hash) return false;
  const candidate = crypto.scryptSync(password, salt, 64);
  const expected = Buffer.from(hash, 'hex');
  return candidate.length === expected.length &&
    crypto.timingSafeEqual(candidate, expected);
}
function sha256(s) {
  return crypto.createHash('sha256').update(String(s)).digest('hex');
}

let config;
if (fs.existsSync(CONFIG_PATH)) {
  config = JSON.parse(fs.readFileSync(CONFIG_PATH, 'utf8'));
} else {
  const password = crypto.randomBytes(9).toString('base64url');
  const macToken = crypto.randomBytes(24).toString('hex');
  config = {
    passwordHash: scryptHash(password),
    macTokenHash: sha256(macToken),
  };
  fs.writeFileSync(CONFIG_PATH, JSON.stringify(config, null, 2),
    { mode: 0o600 });
  fs.writeFileSync(CREDS_PATH,
    'RemoteKey web relay — kredensial awal (ganti password web setelah login)\n' +
    `URL        : https://mjr-dev.my.id/rk/\n` +
    `Password web: ${password}\n` +
    `Token Mac   : ${macToken}\n` +
    'Token Mac dimasukkan ke ~/.remote-key-relay.json di Mac ' +
    '({"url":"wss://mjr-dev.my.id/rk/ws","token":"<token ini>"}).\n',
    { mode: 0o600 });
  log('first run: generated web password + Mac token (see CREDENTIALS.txt)');
}

// --- sessions + login rate limit -----------------------------------
const sessions = new Map(); // token -> expiry ms
const loginFails = new Map(); // ip -> [timestamps]

function makeSession() {
  const token = crypto.randomBytes(32).toString('hex');
  sessions.set(token, Date.now() + SESSION_MS);
  return token;
}
function validSession(token) {
  if (!token) return false;
  const exp = sessions.get(token);
  if (!exp) return false;
  if (Date.now() > exp) { sessions.delete(token); return false; }
  return true;
}
function loginRateLimited(ip) {
  const now = Date.now();
  const arr = (loginFails.get(ip) || []).filter(t => now - t < 15 * 60 * 1000);
  loginFails.set(ip, arr);
  return arr.length >= 5;
}

// --- relay state -----------------------------------------------------
let macSocket = null;              // the one Mac connection
const webClients = new Set();      // {ws, authed}
let overlayText = '';               // v1.14.0 teks untuk penonton
// v1.15.0: saklar pemilik (login) — Voice dan Live Stream bisa
// dimatikan dari sisi server; relay yang menegakkan, bukan UI.
// Persisten di config.json.
function voiceOn() { return config.voiceEnabled !== false; }
function streamOn() { return config.streamEnabled !== false; }
function saveConfig() {
  fs.writeFileSync(CONFIG_PATH, JSON.stringify(config, null, 2),
    { mode: 0o600 });
}
let screenshotAwaitingSince = 0;
let lastFrameAt = 0;               // v1.12.0 live-stream watchdog

function send(ws, obj) {
  if (ws && ws.readyState === 1) ws.send(JSON.stringify(obj));
}
function broadcastStatus() {
  for (const c of webClients) {
    send(c.ws, { type: 'relay_status', macOnline: !!macSocket,
                 authed: c.authed, voice: voiceOn(),
                 stream: streamOn() });
  }
}
// v1.12.0: tell the Mac how many people are watching so it can
// start/stop the live screen stream (nobody watching = the Mac
// captures nothing).
function notifyMacViewers() {
  if (macSocket && macSocket.readyState === 1) {
    // Stream OFF = Mac diberi tahu 0 penonton -> berhenti capture.
    send(macSocket, { type: 'relay_viewers',
                      count: streamOn() ? webClients.size : 0 });
  }
}
// Mac -> web: screenshots go to everyone (read-only viewers exist
// for exactly this); everything else (clipboard, file data, acks,
// now playing, debug) goes to logged-in controllers only.
function fromMac(raw) {
  let type = '';
  try { type = JSON.parse(raw).type || ''; } catch (_) { return; }
  if (type === 'screenshot') {
    screenshotAwaitingSince = 0;
    lastFrameAt = Date.now();
    if (!streamOn()) return;      // v1.15.0 stream dimatikan
  }
  if ((type === 'mac_audio' || type === 'mac_mic') && !voiceOn()) {
    return;                       // v1.15.0 voice dimatikan
  }
  for (const c of webClients) {
    // v1.13.0: Mac system audio is broadcast like the screen —
    // read-only viewers hear it too (owner's choice).
    if (type === 'screenshot' || type === 'mac_audio' ||
        type === 'mac_mic' || c.authed) {
      if (c.ws.readyState !== 1) continue;
      // Live stream backpressure: a slow viewer drops frames
      // instead of lagging further and further behind realtime.
      if (type === 'screenshot' && c.ws.bufferedAmount > 1024 * 1024) {
        continue;
      }
      if ((type === 'mac_audio' || type === 'mac_mic') &&
          c.ws.bufferedAmount > 256 * 1024) {
        continue;
      }
      c.ws.send(raw);
    }
  }
}
// Web -> Mac: controllers only. Viewer control messages are
// dropped here — read-only is enforced by the relay, not the page.
const CONTROL_TYPES = new Set([
  'key', 'mouse_move', 'click', 'scroll', 'release_all', 'text',
  'screenshot', 'power', 'launch', 'kill_front', 'clipboard_get',
  'clipboard_set', 'text_focus', 'media', 'screen_tap',
  'screen_move', 'file_get', 'file_begin', 'file_chunk', 'file_end',
  'file_ack', 'file_error', 'debug', 'terminal_cmd',
]);
function fromWeb(client, raw) {
  let msg;
  try { msg = JSON.parse(raw); } catch (_) { return; }
  if (msg.type === 'ping') { send(client.ws, { type: 'pong' }); return; }
  if (msg.type === 'relay_settings') {
    // v1.15.0: hanya pemilik login yang bisa mengubah saklar.
    if (!client.authed) return;
    if (typeof msg.voice === 'boolean') config.voiceEnabled = msg.voice;
    if (typeof msg.stream === 'boolean') {
      config.streamEnabled = msg.stream;
    }
    saveConfig();
    log(`saklar voice=${voiceOn()} stream=${streamOn()}`);
    broadcastStatus();
    notifyMacViewers();
    return;
  }
  if (msg.type === 'voice') {
    if (!voiceOn()) return;       // v1.15.0 voice dimatikan
    // v1.13.0: voice chat. Everyone on the page (read-only
    // included, owner's choice) can talk: chunks go to the
    // other web clients AND to the Mac, whose server plays
    // them on its speakers. Mic only runs after the visitor
    // taps the sound button and grants browser permission.
    if (typeof msg.data !== 'string' || msg.data.length > 65536) return;
    for (const c of webClients) {
      if (c !== client && c.ws.readyState === 1 &&
          c.ws.bufferedAmount < 256 * 1024) {
        c.ws.send(raw);
      }
    }
    if (macSocket && macSocket.readyState === 1) macSocket.send(raw);
    return;
  }
  if (msg.type === 'overlay_text') {
    // v1.14.0: teks yang diketik pemilik (login) muncul live
    // sebagai overlay di layar SEMUA penonton. Read-only tidak
    // bisa mengubahnya. Teks terakhir disimpan untuk penonton
    // yang baru masuk.
    if (!client.authed) return;
    if (typeof msg.text !== 'string' || msg.text.length > 2000) return;
    overlayText = msg.text;
    for (const c of webClients) {
      if (c.ws.readyState === 1) {
        c.ws.send(JSON.stringify({ type: 'overlay_text',
                                   text: overlayText }));
      }
    }
    return;
  }
  if (!client.authed) return;                    // read-only viewer
  if (!CONTROL_TYPES.has(msg.type)) return;
  if (macSocket && macSocket.readyState === 1) macSocket.send(raw);
  else send(client.ws, { type: 'error', message: 'Mac belum tersambung ke relay' });
}

// v1.12.0: the Mac streams live frames by itself while viewers
// exist (relay_viewers). This pump is only the fallback for an
// older Mac server that does not stream yet: if no frame has
// arrived for 3s while someone watches, ask for one screenshot
// the old way. On a streaming Mac it never fires.
setInterval(() => {
  if (!macSocket || macSocket.readyState !== 1) return;
  if (webClients.size === 0 || !streamOn()) return;
  if (Date.now() - lastFrameAt < 3000) return;
  if (screenshotAwaitingSince &&
      Date.now() - screenshotAwaitingSince < 4000) return;
  screenshotAwaitingSince = Date.now();
  macSocket.send(JSON.stringify({ type: 'screenshot' }));
}, 1000);

// v1.12.0: keep-alive pings — idle relay sockets were dropping
// every ~30s on the first live test.
setInterval(() => {
  if (macSocket && macSocket.readyState === 1) {
    try { macSocket.ping(); } catch (_) { /* ignore */ }
  }
  for (const c of webClients) {
    if (c.ws.readyState === 1) {
      try { c.ws.ping(); } catch (_) { /* ignore */ }
    }
  }
}, 15000);

// --- HTTP ------------------------------------------------------------
function readBody(req) {
  return new Promise(resolve => {
    let data = '';
    req.on('data', chunk => { data += chunk; if (data.length > 65536) req.destroy(); });
    req.on('end', () => {
      try { resolve(JSON.parse(data || '{}')); } catch (_) { resolve({}); }
    });
  });
}
function json(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': 'application/json',
                        'Cache-Control': 'no-store' });
  res.end(body);
}
function clientIp(req) {
  return (req.headers['x-forwarded-for'] || '').split(',')[0].trim() ||
    req.socket.remoteAddress || '?';
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://localhost');
  const p = url.pathname;
  if (p === PREFIX || p === PREFIX + '/') {
    try {
      const html = fs.readFileSync(INDEX_PATH);
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8',
                           'Cache-Control': 'no-store' });
      res.end(html);
    } catch (_) { res.writeHead(500); res.end('index missing'); }
    return;
  }
  if (p === PREFIX + '/api/login' && req.method === 'POST') {
    const ip = clientIp(req);
    if (loginRateLimited(ip)) {
      log(`login rate-limited ip=${ip}`);
      return json(res, 429, { error: 'Terlalu banyak percobaan, tunggu 15 menit' });
    }
    const body = await readBody(req);
    if (scryptVerify(String(body.password || ''), config.passwordHash)) {
      loginFails.delete(ip);
      log(`login OK ip=${ip}`);
      return json(res, 200, { token: makeSession() });
    }
    const arr = loginFails.get(ip) || [];
    arr.push(Date.now());
    loginFails.set(ip, arr);
    log(`login GAGAL ip=${ip}`);
    return json(res, 401, { error: 'Password salah' });
  }
  if (p === PREFIX + '/api/change-password' && req.method === 'POST') {
    const body = await readBody(req);
    if (!validSession(body.token)) return json(res, 401, { error: 'Sesi habis, login lagi' });
    const next = String(body.password || '');
    if (next.length < 8) return json(res, 400, { error: 'Password minimal 8 karakter' });
    config.passwordHash = scryptHash(next);
    fs.writeFileSync(CONFIG_PATH, JSON.stringify(config, null, 2),
      { mode: 0o600 });
    sessions.clear();
    log('password web diganti');
    return json(res, 200, { ok: true });
  }
  if (p === PREFIX + '/api/set-password' && req.method === 'POST') {
    // v1.14.1: link sekali pakai untuk pemilik mengatur password
    // web pilihannya sendiri. Token hanya disimpan sebagai hash +
    // kedaluwarsa di config; sekali dipakai langsung hangus.
    const body = await readBody(req);
    const ok = config.setPasswordTokenHash &&
      Date.now() < (config.setPasswordExpires || 0) &&
      sha256(String(body.token || '')) ===
        config.setPasswordTokenHash;
    if (!ok) return json(res, 401, { error: 'Link tidak berlaku / kedaluwarsa' });
    const next = String(body.password || '');
    if (next.length < 8) return json(res, 400, { error: 'Password minimal 8 karakter' });
    config.passwordHash = scryptHash(next);
    delete config.setPasswordTokenHash;
    delete config.setPasswordExpires;
    fs.writeFileSync(CONFIG_PATH, JSON.stringify(config, null, 2),
      { mode: 0o600 });
    sessions.clear();
    log('password web diatur via link sekali pakai');
    return json(res, 200, { ok: true });
  }
  if (p === PREFIX + '/api/status') {
    return json(res, 200, { macOnline: !!macSocket,
                            viewers: webClients.size });
  }
  res.writeHead(404, { 'Content-Type': 'text/plain' });
  res.end('not found');
});

// --- WebSocket ---------------------------------------------------------
const wss = new WebSocketServer({ noServer: true });
server.on('upgrade', (req, socket, head) => {
  const url = new URL(req.url, 'http://localhost');
  if (url.pathname !== PREFIX + '/ws') { socket.destroy(); return; }
  wss.handleUpgrade(req, socket, head, ws => wss.emit('connection', ws, req));
});

wss.on('connection', (ws, req) => {
  const ip = clientIp(req);
  let role = null;
  let client = null;
  const helloTimer = setTimeout(() => {
    if (!role) ws.close(4001, 'hello timeout');
  }, 5000);

  ws.on('message', rawBuf => {
    const raw = rawBuf.toString();
    if (!role) {
      let msg;
      try { msg = JSON.parse(raw); } catch (_) { ws.close(4002, 'bad hello'); return; }
      if (msg.type !== 'relay_hello') { ws.close(4002, 'bad hello'); return; }
      clearTimeout(helloTimer);
      if (msg.role === 'mac') {
        if (sha256(msg.token || '') !== config.macTokenHash) {
          log(`mac DITOLAK (token salah) ip=${ip}`);
          ws.close(4003, 'bad mac token');
          return;
        }
        if (macSocket && macSocket !== ws) {
          try { macSocket.close(4004, 'replaced'); } catch (_) { /* ignore */ }
        }
        role = 'mac';
        macSocket = ws;
        log(`mac tersambung ip=${ip}`);
        send(ws, { type: 'relay_welcome', role: 'mac' });
        broadcastStatus();
        notifyMacViewers();
        return;
      }
      if (msg.role === 'web') {
        role = 'web';
        client = { ws, authed: validSession(msg.token) };
        webClients.add(client);
        log(`web tersambung ip=${ip} authed=${client.authed} ` +
            `(${webClients.size} penonton)`);
        send(ws, { type: 'relay_welcome', role: 'web',
                   authed: client.authed, macOnline: !!macSocket,
                   overlay: overlayText, voice: voiceOn(),
                   stream: streamOn() });
        notifyMacViewers();
        return;
      }
      ws.close(4002, 'bad role');
      return;
    }
    if (role === 'mac') fromMac(raw);
    else if (client) fromWeb(client, raw);
  });

  ws.on('close', () => {
    clearTimeout(helloTimer);
    if (role === 'mac' && macSocket === ws) {
      macSocket = null;
      log('mac terputus');
      broadcastStatus();
    }
    if (client) {
      webClients.delete(client);
      log(`web terputus ip=${ip} (${webClients.size} penonton)`);
      notifyMacViewers();
    }
  });
  ws.on('error', () => { /* close handler cleans up */ });
});

server.listen(PORT, '127.0.0.1', () => {
  log(`remotekey-relay jalan di 127.0.0.1:${PORT} prefix ${PREFIX}`);
});
