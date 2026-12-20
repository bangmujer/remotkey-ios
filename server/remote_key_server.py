#!/usr/bin/env python3
"""
RemoteKey server for macOS (Hackintosh / Mac).

Listens on 0.0.0.0:8899 so it is reachable over BOTH transports:
  - WiFi / LAN (laptop's LAN IP)
  - USB tethering (macOS gateway is usually 172.20.10.1)

Receives one JSON message per line (see ../PROTOCOL.md) and injects
real keyboard/mouse events via Quartz (CGEvent). This is NOT a USB HID
device: the iPhone talks to this server over a network, and this server
does the injection.

Requirements on the Mac:
  pip install pyobjc-framework-Quartz pyobjc-framework-Cocoa
  System Settings > Privacy & Security > Accessibility: allow Terminal
  (or the Python interpreter you run this with) AND Input Monitoring.
  Screen Recording: allow the same Python for the Layar (Screen) tab.

  Pairing: on first run the server prints a 6-digit code and writes a
  token to ~/.remote-key-token. The iPhone app must send that code once;
  afterwards it reuses the token. Never run this on a public WiFi
  without pairing.

Run:  python3 remote_key_server.py
Stop: Ctrl-C (releases all held keys first)
"""

import json
import os
import random
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time

HOST = "0.0.0.0"
PORT = 8899
TOKEN_PATH = os.path.expanduser("~/.remote-key-token")
PAIR_CODE_PATH = os.path.expanduser("~/.remote-key-pair-code")

# --- v1.6.6: diagnostics --------------------------------------------------
# Server-side counters + the Accessibility self-check, so the iPhone
# app's Debug tab can show whether keystrokes even reach this process
# and whether macOS lets this process inject them at all.
SERVER_STARTED = time.time()
SERVER_STATS = {"messages": 0, "keys": 0, "texts": 0, "clicks": 0,
                "mouse": 0, "clients": 0, "last_message": ""}
STATS_LOCK = threading.Lock()


def check_accessibility():
    """True if THIS process may post CGEvents, False if macOS blocks
    it (Accessibility / Input Monitoring not granted for the Python
    running this server), None if it cannot be determined (not macOS)."""
    try:
        import ctypes
        lib = ctypes.CDLL(
            "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
        lib.AXIsProcessTrusted.restype = ctypes.c_bool
        return bool(lib.AXIsProcessTrusted())
    except Exception:
        return None


# --- v1.6.17: text-field focus check --------------------------------------
# Uses the Accessibility API via ctypes (same pattern as
# check_accessibility, no new pip dependency). Returns
# (focused: bool|None, app: str, role: str):
#   True  — the focused element is an editable text field/area
#   False — the Mac is focused elsewhere (desktop, Finder, a button…)
#   None  — could not be determined (AX error / no permission / not macOS)
# The app treats None as "allow" (fail-open): a detection hiccup must
# never brick typing; the pill shows "?" then.
_AX = None
_AX_STRS = {}


def _ax():
    """Cached ApplicationServices + CoreFoundation handles."""
    global _AX, _AX_STRS
    if _AX is not None:
        return _AX
    import ctypes
    appservices = ctypes.CDLL(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
    corefoundation = ctypes.CDLL(
        "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    # CFStringRef CFStringCreateWithCString(CFAllocatorRef, const char*, CFStringEncoding)
    corefoundation.CFStringCreateWithCString.restype = ctypes.c_void_p
    corefoundation.CFStringCreateWithCString.argtypes = [
        ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]
    # Boolean CFStringGetCString(CFStringRef, char*, CFIndex, CFStringEncoding)
    corefoundation.CFStringGetCString.restype = ctypes.c_bool
    corefoundation.CFStringGetCString.argtypes = [
        ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
    # Boolean CFBooleanGetValue(CFBooleanRef)
    corefoundation.CFBooleanGetValue.restype = ctypes.c_bool
    corefoundation.CFBooleanGetValue.argtypes = [ctypes.c_void_p]
    # void CFRelease(CFTypeRef)
    corefoundation.CFRelease.restype = None
    corefoundation.CFRelease.argtypes = [ctypes.c_void_p]
    # AXUIElementRef AXUIElementCreateSystemWide(void)
    appservices.AXUIElementCreateSystemWide.restype = ctypes.c_void_p
    # AXError AXUIElementCopyAttributeValue(AXUIElementRef, CFStringRef, CFTypeRef*)
    appservices.AXUIElementCopyAttributeValue.restype = ctypes.c_int32
    appservices.AXUIElementCopyAttributeValue.argtypes = [
        ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
    _AX = (appservices, corefoundation)
    # kCFStringEncodingUTF8 = 0x08000100.
    _AX_STRS = {name: corefoundation.CFStringCreateWithCString(
        None, name.encode(), 0x08000100)
        for name in ("AXFocusedUIElement", "AXRole", "AXEditable")}
    return _AX


def _ax_cfstring_to_str(cf, ref):
    if not ref:
        return ""
    import ctypes
    buf = ctypes.create_string_buffer(256)
    if cf.CFStringGetCString(ref, buf, 256, 0x08000100):
        return buf.value.decode("utf-8", "replace")
    return ""


def mac_text_focus():
    """Is the Mac's focused element an editable text field?"""
    try:
        appservices, cf = _ax()
    except Exception:
        return None, "", ""
    try:
        import ctypes
        system = appservices.AXUIElementCreateSystemWide()
        if not system:
            return None, "", ""
        focused = ctypes.c_void_p()
        err = appservices.AXUIElementCopyAttributeValue(
            system, _AX_STRS["AXFocusedUIElement"], ctypes.byref(focused))
        cf.CFRelease(system)
        if err != 0 or not focused.value:
            return None, "", ""
        try:
            role_ref = ctypes.c_void_p()
            err = appservices.AXUIElementCopyAttributeValue(
                focused, _AX_STRS["AXRole"], ctypes.byref(role_ref))
            role = _ax_cfstring_to_str(cf, role_ref.value) if err == 0 else ""
            if role_ref.value:
                cf.CFRelease(role_ref.value)
            editable = False
            ed_ref = ctypes.c_void_p()
            err = appservices.AXUIElementCopyAttributeValue(
                focused, _AX_STRS["AXEditable"], ctypes.byref(ed_ref))
            if err == 0 and ed_ref.value:
                editable = bool(cf.CFBooleanGetValue(ed_ref.value))
                cf.CFRelease(ed_ref.value)
            focused_text = role in ("AXTextField", "AXTextArea") or editable
            app = ""
            try:
                if HAS_APPKIT:
                    front = NSWorkspace.sharedWorkspace().frontmostApplication()
                    if front is not None:
                        app = front.localizedName() or ""
            except Exception:
                pass
            return focused_text, app, role
        finally:
            cf.CFRelease(focused.value)
    except Exception:
        return None, "", ""


def local_ips():
    """LAN IPs of this Mac (WiFi + tether), for the startup banner."""
    ips = []
    try:
        out = subprocess.run(["ifconfig"], capture_output=True,
                             text=True, timeout=5).stdout
        for line in out.splitlines():
            line = line.strip()
            if line.startswith("inet ") and not line.startswith("inet 127."):
                ips.append(line.split()[1])
    except Exception:
        pass
    return ips

try:
    from Quartz import (
        CGDisplayPixelsHigh,
        CGDisplayPixelsWide,
        CGEventCreateKeyboardEvent,
        CGEventCreateMouseEvent,
        CGEventCreateScrollWheelEvent,
        CGEventKeyboardSetUnicodeString,
        CGEventGetLocation,
        CGEventPost,
        CGEventSetFlags,
        CGEventSourceCreate,
        CGMainDisplayID,
        kCGEventFlagMaskAlternate,
        kCGEventFlagMaskCommand,
        kCGEventFlagMaskControl,
        kCGEventFlagMaskSecondaryFn,
        kCGEventFlagMaskShift,
        kCGEventLeftMouseDown,
        kCGEventLeftMouseDragged,
        kCGEventLeftMouseUp,
        kCGEventMouseMoved,
        kCGEventOtherMouseDown,
        kCGEventOtherMouseUp,
        kCGEventRightMouseDown,
        kCGEventRightMouseUp,
        kCGEventScrollWheel,
        kCGHIDEventTap,
        kCGMouseButtonLeft,
        kCGMouseButtonRight,
        kCGMouseButtonCenter,
        # v1.8.2: unit argumen CGEventCreateScrollWheelEvent — sebelumnya
        # kode memakai kCGEventScrollWheel (tipe event = 22) di posisi
        # ini, padahal yang diminta adalah CGScrollEventUnit (0/1);
        # nilainya tidak valid sehingga event scroll tidak berpengaruh.
        kCGScrollEventUnitLine,
    )
    HAS_QUARTZ = True
except Exception as exc:  # noqa: BLE001 - run in dry-run mode without macOS
    HAS_QUARTZ = False
    print(f"[warn] Quartz unavailable ({exc}); running in dry-run mode.", file=sys.stderr)

try:
    from AppKit import NSEvent, NSWorkspace, NSSystemDefined
    HAS_APPKIT = True
except Exception as exc:  # noqa: BLE001 - media keys fall back to plain keycodes
    HAS_APPKIT = False
    print(f"[warn] AppKit unavailable ({exc}); media keys fall back to plain keycodes.",
          file=sys.stderr)

# v1.6.7: macOS media-key types for NSSystemDefined events (subtype 8).
# Plain keycodes do NOT work as media keys: brightness was sent as
# F1/F2 (122/120), which never adjusts brightness on any Mac, and the
# volume keycodes 72/73/74 were ignored by this Hackintosh. The OS
# only treats these as media keys when they arrive as system-defined
# events — the same path a physical keyboard uses.
NX_MEDIA = {
    "volumeup": 0, "volumedown": 1,
    "brightnessup": 2, "brightnessdown": 3,
    "mute": 7, "play": 16, "next": 17, "previous": 18,
}
# Fallback plain keycodes when AppKit is missing (v1.1 behaviour).
MEDIA_KEYCODE_FALLBACK = {
    "volumeup": 72, "volumedown": 73, "mute": 74, "play": 100,
}

# macOS keycodes for the keys the iOS keyboard sends.
KEYCODES = {
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
    "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
    "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22,
    "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
    "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
    "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41,
    "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
    "tab": 48, "space": 49, "`": 50, "delete": 51, "esc": 53,
    "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
    "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111,
    "left": 123, "right": 124, "down": 125, "up": 126,
    "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    # v1.1 media keys (macOS keycodes used by the iOS media row).
    "volumeup": 72, "volumedown": 73, "mute": 74,
}

MOD_FLAGS = {
    "shift": kCGEventFlagMaskShift if HAS_QUARTZ else 0,
    "ctrl": kCGEventFlagMaskControl if HAS_QUARTZ else 0,
    "alt": kCGEventFlagMaskAlternate if HAS_QUARTZ else 0,   # Option
    "cmd": kCGEventFlagMaskCommand if HAS_QUARTZ else 0,     # Command
    "fn": kCGEventFlagMaskSecondaryFn if HAS_QUARTZ else 0,  # Fn (globe)
}

BUTTONS = {
    "left": (kCGEventLeftMouseDown, kCGEventLeftMouseUp, kCGMouseButtonLeft)
    if HAS_QUARTZ else (0, 0, 0),
    "right": (kCGEventRightMouseDown, kCGEventRightMouseUp, kCGMouseButtonRight)
    if HAS_QUARTZ else (0, 0, 0),
    "middle": (kCGEventOtherMouseDown, kCGEventOtherMouseUp, kCGMouseButtonCenter)
    if HAS_QUARTZ else (0, 0, 0),
}


def load_token():
    try:
        with open(TOKEN_PATH) as f:
            return f.read().strip()
    except OSError:
        return None


def save_token(token):
    with open(TOKEN_PATH, "w") as f:
        f.write(token)
    os.chmod(TOKEN_PATH, 0o600)


class Injector:
    """Holds the pressed-key state so a disconnect never leaves a key stuck."""

    def __init__(self):
        self.source = CGEventSourceCreate(0) if HAS_QUARTZ else None
        self.held_keys = set()
        self.held_buttons = set()
        self.lock = threading.Lock()

    def _flags(self, mods):
        flags = 0
        for mod in mods or []:
            flags |= MOD_FLAGS.get(mod, 0)
        return flags

    def key(self, code, down, mods):
        if not HAS_QUARTZ:
            print(f"[dry-run] key code={code} down={down} mods={mods}")
            return
        with self.lock:
            event = CGEventCreateKeyboardEvent(self.source, code, down)
            CGEventSetFlags(event, self._flags(mods))
            CGEventPost(kCGHIDEventTap, event)
            if down:
                self.held_keys.add(code)
            else:
                self.held_keys.discard(code)

    def media_key(self, name):
        """v1.6.7: post a real macOS media key (volume / brightness /
        play / next / previous) as an NSSystemDefined event. Returns
        True if an event was posted."""
        nx = NX_MEDIA.get(name)
        if nx is None:
            return False
        if HAS_APPKIT:
            # data1 = (key type << 16) | key state (0xA00 down, 0xB00 up);
            # subtype 8 = media key; data2 is unused (-1).
            for down in (True, False):
                data1 = (nx << 16) | (0xA00 if down else 0xB00)
                ev = NSEvent.otherEventWithType_location_modifierFlags_timestamp_windowNumber_context_subtype_data1_data2_(
                    NSSystemDefined, (0, 0), 0, 0, 0, None, 8, data1, -1)
                CGEventPost(kCGHIDEventTap, ev.CGEvent())
            return True
        # No AppKit (pyobjc-framework-Cocoa not installed): fall back to
        # the v1.1 plain-keycode post for the keys that have one.
        code = MEDIA_KEYCODE_FALLBACK.get(name)
        if code is None:
            print(f"[warn] media key '{name}' needs AppKit (no keycode fallback); skipped.",
                  flush=True)
            return False
        self.key(code, True, [])
        self.key(code, False, [])
        return True

    def mouse_move(self, dx, dy):
        self.mouse_move_relative(dx, dy)

    def mouse_move_relative(self, dx, dy):
        if not HAS_QUARTZ:
            return
        # Get current position via a mouse-moved event's location trick:
        # create a dummy event, read its location, then post a moved event.
        from Quartz import CGEventCreate, CGEventGetLocation as _get_loc
        dummy = CGEventCreate(None)
        x, y = _get_loc(dummy)
        event = CGEventCreateMouseEvent(self.source, kCGEventMouseMoved,
                                        (x + dx, y + dy), 0)
        CGEventPost(kCGHIDEventTap, event)

    def click(self, button, action):
        if not HAS_QUARTZ:
            print(f"[dry-run] click {button} {action}")
            return
        down_ev, up_ev, btn = BUTTONS.get(button, BUTTONS["left"])
        from Quartz import CGEventCreate, CGEventGetLocation as _get_loc
        x, y = _get_loc(CGEventCreate(None))

        def post(ev_type):
            event = CGEventCreateMouseEvent(self.source, ev_type, (x, y), btn)
            CGEventPost(kCGHIDEventTap, event)

        with self.lock:
            if action == "down":
                post(down_ev)
                self.held_buttons.add(button)
            elif action == "up":
                post(up_ev)
                self.held_buttons.discard(button)
            elif action == "tap":
                post(down_ev)
                post(up_ev)
            elif action == "double":
                post(down_ev); post(up_ev); post(down_ev); post(up_ev)

    def click_at(self, button, x, y):
        """v1.6.8: click at an absolute screen point (no position read:
        the click must land exactly where the move put it)."""
        if not HAS_QUARTZ:
            print(f"[dry-run] click_at {button} {x},{y}")
            return
        down_ev, up_ev, btn = BUTTONS.get(button, BUTTONS["left"])
        with self.lock:
            for ev_type in (down_ev, up_ev):
                event = CGEventCreateMouseEvent(self.source, ev_type, (x, y), btn)
                CGEventPost(kCGHIDEventTap, event)

    def mouse_move_absolute(self, x, y):
        if not HAS_QUARTZ:
            return
        event = CGEventCreateMouseEvent(self.source, kCGEventMouseMoved, (x, y), 0)
        CGEventPost(kCGHIDEventTap, event)

    def screen_tap(self, fx, fy, button="left"):
        """v1.6.8: tap on the iPhone screenshot -> move the cursor to
        that fraction of the main display and click there."""
        if not HAS_QUARTZ:
            print(f"[dry-run] screen_tap {fx:.2f},{fy:.2f} {button}")
            return
        w = CGDisplayPixelsWide(CGMainDisplayID())
        h = CGDisplayPixelsHigh(CGMainDisplayID())
        x, y = int(fx * w), int(fy * h)
        self.mouse_move_absolute(x, y)
        self.click_at(button, x, y)

    def screen_move(self, fx, fy):
        """v1.6.8: drag on the iPhone screenshot -> move the cursor to
        that fraction of the main display."""
        if not HAS_QUARTZ:
            return
        w = CGDisplayPixelsWide(CGMainDisplayID())
        h = CGDisplayPixelsHigh(CGMainDisplayID())
        self.mouse_move_absolute(int(fx * w), int(fy * h))

    def type_text(self, text):
        """v1.1: type a whole string (clipboard paste) as Unicode keystrokes."""
        if not HAS_QUARTZ:
            print(f"[dry-run] type text: {text!r}")
            return
        if not text:
            return
        # v1.5.3: panjang dihitung dalam unit UTF-16, bukan jumlah
        # karakter Python — emoji di luar BMP butuh 2 unit; kalau
        # pakai len(text), hanya setengah karakternya yang terkirim.
        utf16_len = len(text.encode("utf-16-le")) // 2
        with self.lock:
            down = CGEventCreateKeyboardEvent(self.source, 0, True)
            CGEventKeyboardSetUnicodeString(down, utf16_len, text)
            CGEventPost(kCGHIDEventTap, down)
            up = CGEventCreateKeyboardEvent(self.source, 0, False)
            CGEventKeyboardSetUnicodeString(up, utf16_len, text)
            CGEventPost(kCGHIDEventTap, up)

    def scroll(self, dx, dy):
        if not HAS_QUARTZ:
            print(f"[dry-run] scroll dx={dx} dy={dy}")
            return
        # v1.8.2: argumen ke-2 adalah CGScrollEventUnit (Line), BUKAN
        # kCGEventScrollWheel (tipe event). Nilai lama (22) tidak valid
        # -> scroll 2 jari tidak berpengaruh sama sekali di Mac.
        event = CGEventCreateScrollWheelEvent(self.source, kCGScrollEventUnitLine, 2, dy, dx)
        CGEventPost(kCGHIDEventTap, event)

    def release_all(self):
        if not HAS_QUARTZ:
            return
        with self.lock:
            for code in list(self.held_keys):
                event = CGEventCreateKeyboardEvent(self.source, code, False)
                CGEventPost(kCGHIDEventTap, event)
            self.held_keys.clear()
            for button in list(self.held_buttons):
                _, up_ev, btn = BUTTONS[button]
                from Quartz import CGEventCreate, CGEventGetLocation as _get_loc
                x, y = _get_loc(CGEventCreate(None))
                event = CGEventCreateMouseEvent(self.source, up_ev, (x, y), btn)
                CGEventPost(kCGHIDEventTap, event)
            self.held_buttons.clear()


# --- Touch Bar / Now Playing (v1.2) -------------------------------------
# The server asks macOS what is playing (Music app first, Spotify as
# fallback) via AppleScript and pushes it to the iPhone, which shows it
# in its Touch Bar strip + lyrics panel. Lyrics only exist in the
# Music app — Spotify does not expose lyrics via AppleScript.
# Fields are joined with "§" (a character that never appears in song
# metadata); lyrics keep their real newlines inside the JSON string.

HAS_OSASCRIPT = shutil.which("osascript") is not None

_MUSIC_SCRIPT = """
tell application "Music"
  if it is running then
    set st to player state as text
    if st is not equal to "stopped" then
      set tr to current track
      try
        set ly to lyrics of tr
      on error
        set ly to ""
      end try
      return "Music" & "§" & st & "§" & (name of tr) & "§" & (artist of tr) & "§" & (album of tr) & "§" & ly
    end if
  end if
end tell
return ""
"""

_SPOTIFY_SCRIPT = """
tell application "Spotify"
  if it is running then
    set st to player state as text
    if st is not equal to "stopped" then
      return "Spotify" & "§" & st & "§" & (name of current track) & "§" & (artist of current track) & "§" & (album of current track) & "§"
    end if
  end if
end tell
return ""
"""

# v1.3: more sources — films (mpv with live subtitles, QuickTime) and
# browsers (YouTube / YouTube Music tab title). Musixmatch cannot be a
# source: its Mac app shows synced lyrics on screen but exposes no
# lyrics (and no AppleScript dictionary) to other apps, so there is
# nothing for the server to read from it.

_QUICKTIME_SCRIPT = """
tell application "QuickTime Player"
  if it is running then
    if (count of documents) > 0 then
      set d to front document
      return (name of d) & "§" & (playing of d as text)
    end if
  end if
end tell
return ""
"""

_SAFARI_TAB_SCRIPT = """
tell application "Safari"
  if it is running then
    try
      return name of current tab of front window
    end try
  end if
end tell
return ""
"""

_CHROME_TAB_SCRIPT = """
tell application "Google Chrome"
  if it is running then
    try
      return title of active tab of front window
    end try
  end if
end tell
return ""
"""

MPV_SOCKET = "/tmp/mpvsocket"


def _osascript(script):
    try:
        out = subprocess.run(["osascript", "-e", script],
                             capture_output=True, text=True, timeout=5)
        return out.stdout.strip()
    except Exception:
        return ""


# --- v1.6.0: screenshot, power, launch app, clipboard Mac -> iPhone ---

# Allowlist for {"type":"launch"} — only these apps can be activated,
# so a client can never run an arbitrary command through this server.
ALLOWED_APPS = {
    "Safari", "Finder", "Terminal", "Notes", "Music", "Mail",
    "Calendar", "Photos", "Messages", "FaceTime", "System Settings",
    "Preview", "TextEdit", "Calculator", "Maps",
}


def take_screenshot():
    """Capture the main display as a downscaled JPEG.

    Returns (base64_string, None) on success, (None, error) on failure.
    Needs Screen Recording permission for the Terminal / Python running
    this server — macOS prompts for it on the first attempt.
    """
    import base64
    import tempfile
    tmpdir = tempfile.mkdtemp(prefix="remotkey-shot-")
    raw = os.path.join(tmpdir, "shot.jpg")
    small = os.path.join(tmpdir, "small.jpg")
    try:
        # v1.8.2: -C ikut memotret kursor mouse Mac di screenshot,
        # supaya kursor kelihatan di tab Layar (sebelumnya foto tidak
        # pernah berisi kursor).
        subprocess.run(["screencapture", "-x", "-C", "-t", "jpg", raw],
                       check=True, timeout=20)
        # Downscale to max 1200px wide so one screenshot stays fast
        # to transfer (a Retina JPEG is several MB unscaled).
        try:
            subprocess.run(["sips", "-Z", "1200", raw, "--out", small],
                           check=True, timeout=20, capture_output=True)
            path = small if os.path.exists(small) else raw
        except Exception:
            path = raw
        with open(path, "rb") as f:
            return base64.b64encode(f.read()).decode("ascii"), None
    except Exception as exc:  # noqa: BLE001 - report the reason to the app
        return None, str(exc)
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


# v1.12.2: anti-mirror. If the relay page itself is open on the
# Mac, a plain display capture shows the page showing the page
# showing the page… (recursive tunnel). So when a window whose
# title contains the relay page title exists, capture only the
# windows BELOW it — the relay window (and anything above it)
# is excluded and the tunnel disappears. Window search is
# cached for 2s so it does not run on every frame.
_RELAY_WINDOW_CACHE = {"at": 0.0, "window_id": None}


def _relay_window_id(Quartz):
    now = time.time()
    if now - _RELAY_WINDOW_CACHE["at"] < 2.0:
        return _RELAY_WINDOW_CACHE["window_id"]
    found = None
    try:
        windows = Quartz.CGWindowListCopyWindowInfo(
            Quartz.kCGWindowListOptionOnScreenOnly,
            Quartz.kCGNullWindowID) or []
        for win in windows:
            name = win.get("kCGWindowName") or ""
            if "RemoteKey" in name and "Kontrol Mac" in name:
                found = win.get("kCGWindowNumber")
                break
    except Exception:  # noqa: BLE001 - fall back to full capture
        found = None
    _RELAY_WINDOW_CACHE["at"] = now
    _RELAY_WINDOW_CACHE["window_id"] = found
    return found


def _capture_display_image(Quartz):
    window_id = _relay_window_id(Quartz)
    if window_id:
        try:
            bounds = Quartz.CGDisplayBounds(Quartz.CGMainDisplayID())
            image = Quartz.CGWindowListCreateImage(
                bounds,
                Quartz.kCGWindowListOptionOnScreenBelowWindow,
                window_id,
                Quartz.kCGWindowImageDefault)
            if image is not None:
                return image
        except Exception:  # noqa: BLE001
            pass
    return Quartz.CGDisplayCreateImage(Quartz.CGMainDisplayID())


def capture_frame_fast(max_width=1280, quality=0.55):
    """v1.12.0: one live-stream frame, captured in-process.

    CGDisplayCreateImage + NSBitmapImageRep JPEG encode is far
    faster than forking screencapture+sips per frame, which is
    what makes a realtime (video-like) stream possible. The
    cursor is drawn manually because CGDisplayCreateImage does
    not composite it. Returns (base64, None) or (None, error).
    """
    import base64
    try:
        import Quartz
        from AppKit import (NSBitmapImageRep, NSCursor, NSEvent,
                            NSImage, NSJPEGFileType,
                            NSImageCompressionFactor)
        from Foundation import NSMakeRect, NSMakeSize
        cg_image = _capture_display_image(Quartz)
        if cg_image is None:
            return None, "CGDisplayCreateImage gagal (izin Screen Recording?)"
        rep = NSBitmapImageRep.alloc().initWithCGImage_(cg_image)
        src_w, src_h = rep.pixelsWide(), rep.pixelsHigh()
        if src_w <= 0 or src_h <= 0:
            return None, "frame kosong"
        scale = min(1.0, max_width / float(src_w))
        dst_w = max(1, int(src_w * scale))
        dst_h = max(1, int(src_h * scale))
        img = NSImage.alloc().initWithSize_(NSMakeSize(dst_w, dst_h))
        img.lockFocus()
        try:
            rep.drawInRect_(NSMakeRect(0, 0, dst_w, dst_h))
            # Cursor: NSEvent.mouseLocation is in points with the
            # origin at the BOTTOM-left of the main screen; the
            # image we are drawing into uses the same convention,
            # so scale points -> pixels and offset by the hot spot.
            try:
                from AppKit import NSScreen
                frame = NSScreen.mainScreen().frame()
                loc = NSEvent.mouseLocation()
                cursor = NSCursor.currentSystemCursor()
                cimg = cursor.image()
                hot = cursor.hotSpot()
                cx = (loc.x / frame.size.width) * dst_w - hot.x * scale
                cy = (loc.y / frame.size.height) * dst_h - \
                    (cimg.size().height - hot.y) * scale
                cimg.drawInRect_(NSMakeRect(
                    cx, cy, cimg.size().width * scale,
                    cimg.size().height * scale))
            except Exception:  # noqa: BLE001 - cursor is cosmetic
                pass
        finally:
            img.unlockFocus()
        tiff = img.TIFFRepresentation()
        out_rep = NSBitmapImageRep.imageRepWithData_(tiff)
        jpeg = out_rep.representationUsingType_properties_(
            NSJPEGFileType, {NSImageCompressionFactor: quality})
        if jpeg is None:
            return None, "encode JPEG gagal"
        return base64.b64encode(bytes(jpeg)).decode("ascii"), None
    except Exception as exc:  # noqa: BLE001
        return None, str(exc)


def screen_stream_loop(conn, send_lock, stop_event, stream_state):
    """v1.12.0: push live frames while stream_state['enabled'].

    Change detection: identical consecutive frames are skipped
    (a static desktop costs ~nothing), but one frame per second
    is always sent so viewers can tell the stream is alive.
    Falls back to the slow screencapture path if the fast
    capture is unavailable on this Mac.
    """
    import hashlib
    last_hash = None
    last_sent = 0.0
    fast_ok = True
    while not stop_event.is_set():
        if not stream_state.get("enabled"):
            time.sleep(0.2)
            last_hash = None
            continue
        fps = min(15.0, max(1.0, float(stream_state.get("fps", 10))))
        started = time.time()
        if fast_ok:
            data, err = capture_frame_fast()
            if data is None:
                fast_ok = False
                print(f"[stream] capture cepat gagal ({err}), "
                      "pakai screencapture", flush=True)
        if not fast_ok:
            data, err = take_screenshot()
        if data:
            digest = hashlib.md5(data.encode()).hexdigest()
            if digest != last_hash or started - last_sent >= 1.0:
                try:
                    with send_lock:
                        conn.sendall((json.dumps(
                            {"type": "screenshot", "data": data,
                             "live": True}) + "\n").encode())
                    last_hash = digest
                    last_sent = started
                except OSError:
                    return
        elapsed = time.time() - started
        time.sleep(max(0.01, 1.0 / fps - elapsed))


# --- v1.13.0: suara dua arah -------------------------------------
# Web -> Mac: potongan voice PCM int16 mono 16 kHz dari halaman
# web dimainkan di speaker Mac (AVAudioEngine; fallback afplay).
# Mac -> web: audio sistem Mac ditangkap ScreenCaptureKit dan
# dikirim sebagai mac_audio PCM int16 mono 16 kHz ke penonton.
# Semua degradasi anggun: kalau framework/izin tidak ada, fitur
# lain tetap jalan dan log menjelaskan sebabnya.

_VOICE_PLAYER = {"engine": None, "node": None, "format": None,
                 "failed": False, "last_play": 0.0}
_VOICE_LOCK = threading.Lock()


def play_voice_chunk(b64_data):
    """Mainkan satu potongan voice dari web di speaker Mac."""
    import array
    import base64
    try:
        raw = base64.b64decode(b64_data)
    except Exception:  # noqa: BLE001
        return
    if len(raw) < 2:
        return
    samples = array.array("h")
    samples.frombytes(raw[:len(raw) - (len(raw) % 2)])
    with _VOICE_LOCK:
        _VOICE_PLAYER["last_play"] = time.time()
        if _VOICE_PLAYER["failed"]:
            _play_voice_afplay(raw)
            return
        try:
            if _VOICE_PLAYER["engine"] is None:
                from AVFoundation import (AVAudioEngine,
                                          AVAudioFormat,
                                          AVAudioPlayerNode)
                engine = AVAudioEngine.alloc().init()
                node = AVAudioPlayerNode.alloc().init()
                fmt = AVAudioFormat.alloc().initWithCommonFormat_sampleRate_channels_interleaved_(
                    1, 16000.0, 1, False)  # float32, 16 kHz, mono
                engine.attachNode_(node)
                engine.connect_to_format_(node, engine.mainMixerNode(), fmt)
                engine.prepare()
                ok, err = engine.startAndReturnError_(None)
                if not ok:
                    raise RuntimeError(str(err))
                node.play()
                _VOICE_PLAYER.update(engine=engine, node=node, format=fmt)
                print("[voice] speaker Mac siap (AVAudioEngine)", flush=True)
            from AVFoundation import AVAudioPCMBuffer
            fmt = _VOICE_PLAYER["format"]
            buf = AVAudioPCMBuffer.alloc().initWithPCMFormat_frameCapacity_(
                fmt, len(samples))
            buf.setFrameLength_(len(samples))
            channel = buf.floatChannelData()[0]
            for i, s in enumerate(samples):
                channel[i] = s / 32768.0
            _VOICE_PLAYER["node"].scheduleBuffer_completionHandler_(
                buf, None)
        except Exception as exc:  # noqa: BLE001
            print(f"[voice] AVAudioEngine gagal ({exc}), pakai afplay",
                  flush=True)
            _VOICE_PLAYER["failed"] = True
            _play_voice_afplay(raw)


def _play_voice_afplay(raw_pcm):
    """Fallback: tulis WAV kecil lalu afplay (ada jeda antar potongan)."""
    import struct
    import tempfile
    try:
        header = (b"RIFF" + struct.pack("<I", 36 + len(raw_pcm)) +
                  b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1,
                                            16000, 32000, 2, 16) +
                  b"data" + struct.pack("<I", len(raw_pcm)))
        fd, path = tempfile.mkstemp(suffix=".wav", prefix="rk-voice-")
        with os.fdopen(fd, "wb") as fh:
            fh.write(header + raw_pcm)
        subprocess.Popen(
            ["afplay", path],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:  # noqa: BLE001
        pass


_MAC_AUDIO_DELEGATE_CLASS = None


def _mac_audio_delegate():
    """Instance delegate ScreenCaptureKit; kelasnya dibuat sekali."""
    global _MAC_AUDIO_DELEGATE_CLASS
    if _MAC_AUDIO_DELEGATE_CLASS is None:
        from Foundation import NSObject

        class RemoteKeyMacAudioDelegate(NSObject):
            capture = None

            def stream_didOutputSampleBuffer_ofType_(
                    self, stream, sample_buffer, output_type):
                if self.capture is not None:
                    try:
                        self.capture._handle(sample_buffer)
                    except Exception:  # noqa: BLE001
                        pass

            def stream_didStopWithError_(self, stream, error):
                print(f"[mac-audio] stream berhenti: {error}",
                      flush=True)
                if self.capture is not None:
                    self.capture.stream = None

        _MAC_AUDIO_DELEGATE_CLASS = RemoteKeyMacAudioDelegate
    return _MAC_AUDIO_DELEGATE_CLASS.alloc().init()


class _MacAudioCapture:
    """ScreenCaptureKit audio sistem -> callback PCM int16 16 kHz."""

    def __init__(self, on_pcm):
        self.on_pcm = on_pcm
        self.stream = None
        self.delegate = None
        self.failed = False

    def start(self):
        if self.stream is not None or self.failed:
            return
        try:
            import ScreenCaptureKit as SCK

            capture = self
            # v1.13.2: kelas delegate didefinisikan SEKALI saja.
            # Mendefinisikannya ulang tiap start melempar
            # "Delegate is overriding existing Objective-C class"
            # (terlihat di log Mac pemilik, 2026-12-13).
            self.delegate = _mac_audio_delegate()
            self.delegate.capture = capture

            def content_ready(content, error):
                if error is not None or content is None:
                    print(f"[mac-audio] konten gagal: {error}", flush=True)
                    capture.failed = True
                    return
                try:
                    displays = content.displays()
                    if not displays:
                        capture.failed = True
                        return
                    config = SCK.SCStreamConfiguration.alloc().init()
                    config.setCapturesAudio_(True)
                    config.setSampleRate_(48000)
                    config.setChannelCount_(2)
                    config.setWidth_(2)
                    config.setHeight_(2)
                    # v1.13.2: tanpa setMinimumFrameInterval —
                    # Quartz.CMTimeMake tidak ada di pyobjc ini
                    # ("setup gagal: CMTimeMake" di log pemilik);
                    # default-nya cukup untuk stream audio saja.
                    filt = SCK.SCContentFilter.alloc(
                    ).initWithDisplay_excludingWindows_(displays[0], [])
                    stream = SCK.SCStream.alloc(
                    ).initWithFilter_configuration_delegate_(
                        filt, config, capture.delegate)
                    from Foundation import NSOperationQueue
                    queue = NSOperationQueue.alloc().init()
                    ok, err = stream.addStreamOutput_type_sampleHandlerQueue_error_(
                        capture.delegate,
                        SCK.SCStreamOutputTypeAudio, queue, None)
                    if not ok:
                        print(f"[mac-audio] addStreamOutput gagal: {err}",
                              flush=True)
                        capture.failed = True
                        return
                    # v1.13.4: pegang referensi KUAT ke semua objek
                    # capture selama stream jalan. Laporan crash Mac
                    # pemilik: "API MISUSE: Resurrection of an object"
                    # di queue replayd — objek lokal (config/filter/
                    # queue/content) terlepas lalu dipakai lagi.
                    capture._keepalive = (content, config, filt, queue,
                                          stream, capture.delegate)
                    capture.stream = stream

                    def started(error):
                        if error is not None:
                            print(f"[mac-audio] start gagal: {error}",
                                  flush=True)
                            capture.failed = True
                            capture.stream = None
                        else:
                            print("[mac-audio] audio sistem Mac jalan",
                                  flush=True)
                    stream.startCaptureWithCompletionHandler_(started)
                except Exception as exc:  # noqa: BLE001
                    print(f"[mac-audio] setup gagal: {exc}", flush=True)
                    capture.failed = True

            SCK.SCShareableContent.getShareableContentWithCompletionHandler_(
                content_ready)
        except Exception as exc:  # noqa: BLE001
            print(f"[mac-audio] ScreenCaptureKit tidak tersedia: {exc}",
                  flush=True)
            self.failed = True

    def stop(self):
        if self.stream is not None:
            try:
                self.stream.stopCaptureWithCompletionHandler_(
                    lambda error: None)
            except Exception:  # noqa: BLE001
                pass
            self.stream = None

    def _handle(self, sample_buffer):
        """CMSampleBuffer float32 stereo 48 kHz -> int16 mono 16 kHz."""
        import array
        import Quartz
        block = Quartz.CMSampleBufferGetDataBuffer(sample_buffer)
        if block is None:
            return
        length = Quartz.CMBlockBufferGetDataLength(block)
        if length < 8:
            return
        status, _total, data_ptr = Quartz.CMBlockBufferGetDataPointer(
            block, 0, None, None)
        if status != 0 or data_ptr is None:
            return
        raw = bytes(data_ptr[:length]) if not isinstance(
            data_ptr, (bytes, bytearray)) else bytes(data_ptr)
        floats = array.array("f")
        floats.frombytes(raw[:len(raw) - (len(raw) % 4)])
        # SCK mengirim float32; layout umum: interleaved stereo.
        # Downmix pasangan L/R lalu desimasi 48k -> 16k (rata-rata 3).
        frames = len(floats) // 2
        if frames < 3:
            return
        mono = [(floats[i * 2] + floats[i * 2 + 1]) * 0.5
                for i in range(frames)]
        out = array.array("h")
        for i in range(0, frames - 2, 3):
            v = (mono[i] + mono[i + 1] + mono[i + 2]) / 3.0
            out.append(max(-32768, min(32767, int(v * 32767))))
        if out:
            self.on_pcm(out.tobytes())


_MAC_AUDIO = {"capture": None, "senders": set()}


def set_mac_audio_enabled(client_key, enabled, send_json):
    """Nyalakan/matikan kiriman audio Mac untuk satu klien stream."""
    senders = _MAC_AUDIO["senders"]
    if enabled:
        senders.add((client_key, send_json))
    else:
        _MAC_AUDIO["senders"] = {(k, s) for (k, s) in senders
                                 if k != client_key}
        senders = _MAC_AUDIO["senders"]
    # v1.13.3: capture audio+mic jalan di PROSES ANAK terpisah.
    # Di Mac pemilik, capture in-process membuat Python crash
    # ("Python quit unexpectedly" berulang, server ikut mati).
    # Proses anak yang crash hanya mematikan suaranya, server
    # utama (keyboard/mouse/layar) tetap hidup.
    if senders:
        _start_audio_helper()
    else:
        _stop_audio_helper()


class _MacMicCapture:
    """v1.13.1: mic Mac (termasuk AirPods/headset yang tersambung
    ke Mac) -> PCM int16 mono 16 kHz untuk penonton web.

    AVAudioEngine input tap. Butuh izin Microphone untuk proses
    Python ini; kalau ditolak, log menjelaskan dan fitur lain
    tetap jalan.
    """

    def __init__(self, on_pcm):
        self.on_pcm = on_pcm
        self.engine = None
        self.failed = False

    def start(self):
        if self.engine is not None or self.failed:
            return
        try:
            from AVFoundation import AVAudioEngine
            engine = AVAudioEngine.alloc().init()
            input_node = engine.inputNode()
            capture = self

            def tap(buffer, when):
                try:
                    capture._handle(buffer)
                except Exception:  # noqa: BLE001
                    pass

            input_node.installTapOnBus_bufferSize_format_block_(
                0, 4096, None, tap)
            engine.prepare()
            ok, err = engine.startAndReturnError_(None)
            if not ok:
                raise RuntimeError(str(err))
            self.engine = engine
            print("[mac-mic] mic Mac jalan (suara ke penonton)",
                  flush=True)
        except Exception as exc:  # noqa: BLE001
            print(f"[mac-mic] mic Mac gagal: {exc} "
                  "(cek izin Microphone untuk Python di System "
                  "Settings > Privacy & Security)", flush=True)
            self.failed = True

    def stop(self):
        if self.engine is not None:
            try:
                self.engine.inputNode().removeTapOnBus_(0)
                self.engine.stop()
            except Exception:  # noqa: BLE001
                pass
            self.engine = None

    def _handle(self, buffer):
        import array
        fmt = buffer.format()
        rate = float(fmt.sampleRate())
        channels = int(fmt.channelCount())
        frames = int(buffer.frameLength())
        if frames <= 0 or rate <= 0 or channels <= 0:
            return
        # v1.13.5: mic AirPods/headset Bluetooth (profil HFP)
        # memberi format int16 interleaved, BUKAN float
        # non-interleaved seperti mic bawaan — membaca
        # floatChannelData pada format itu yang diduga membuat
        # crash (pemilik: mic bawaan normal, AirPods crash).
        # Tangani semua format umum secara eksplisit.
        common = int(fmt.commonFormat())  # 1=f32 2=f64 3=i16 4=i32
        interleaved = bool(fmt.isInterleaved())
        if not getattr(self, "_fmt_logged", False):
            self._fmt_logged = True
            print(f"[mac-mic] format mic: rate={rate:.0f} "
                  f"kanal={channels} common={common} "
                  f"interleaved={interleaved}", flush=True)
        mono = [0.0] * frames
        if common == 1 and not interleaved:
            channel_data = buffer.floatChannelData()
            if channel_data is None:
                return
            for ch in range(channels):
                data = channel_data[ch]
                for i in range(frames):
                    mono[i] += data[i] / channels
        elif common == 1 and interleaved:
            data = buffer.floatChannelData()[0]
            for i in range(frames):
                total = 0.0
                for ch in range(channels):
                    total += data[i * channels + ch]
                mono[i] = total / channels
        elif common == 3:  # int16 (AirPods HFP)
            raw = buffer.int16ChannelData()
            if raw is None:
                return
            if interleaved:
                data = raw[0]
                for i in range(frames):
                    total = 0.0
                    for ch in range(channels):
                        total += data[i * channels + ch]
                    mono[i] = total / channels / 32768.0
            else:
                for ch in range(channels):
                    data = raw[ch]
                    for i in range(frames):
                        mono[i] += data[i] / channels / 32768.0
        elif common == 4:  # int32
            raw = buffer.int32ChannelData()
            if raw is None:
                return
            if interleaved:
                data = raw[0]
                for i in range(frames):
                    total = 0.0
                    for ch in range(channels):
                        total += data[i * channels + ch]
                    mono[i] = total / channels / 2147483648.0
            else:
                for ch in range(channels):
                    data = raw[ch]
                    for i in range(frames):
                        mono[i] += (data[i] / channels
                                    / 2147483648.0)
        else:
            return  # format tak dikenal: diam, jangan crash
        ratio = rate / 16000.0
        out_len = int(frames / ratio)
        out = array.array("h")
        for i in range(out_len):
            start = int(i * ratio)
            end = min(frames, int((i + 1) * ratio))
            if end <= start:
                end = start + 1
            v = sum(mono[start:end]) / (end - start)
            out.append(max(-32768, min(32767, int(v * 32767))))
        if out:
            self.on_pcm(out.tobytes())


_MAC_MIC = {"capture": None}


def _sync_mac_mic():
    """Mic Mac mengikuti ada/tidaknya penonton (senders audio)."""
    import base64
    if _MAC_AUDIO["senders"] and _MAC_MIC["capture"] is None:
        def on_pcm(pcm):
            if time.time() - _VOICE_PLAYER["last_play"] < 0.35:
                return
            payload = {"type": "mac_mic",
                       "data": base64.b64encode(pcm).decode("ascii")}
            for _key, sender in list(_MAC_AUDIO["senders"]):
                try:
                    sender(payload)
                except Exception:  # noqa: BLE001
                    pass

        capture = _MacMicCapture(on_pcm)
        _MAC_MIC["capture"] = capture
        capture.start()
    elif not _MAC_AUDIO["senders"] and _MAC_MIC["capture"] is not None:
        _MAC_MIC["capture"].stop()
        _MAC_MIC["capture"] = None


# --- v1.13.3: helper proses anak untuk capture audio+mic --------
# v1.14.2: DUA proses anak terpisah — audio sistem
# (ScreenCaptureKit/replayd) dan mic (AVAudioEngine). Laporan
# crash pemilik 2026-12-13 02:42: keduanya start bersamaan di
# satu proses saat AirPods aktif -> replayd "Resurrection of an
# object" di dispatch_source_create, sementara thread utama
# sedang inisialisasi inputNode AirPods. Dipisah, race itu
# hilang dan crash satu jalur tidak mematikan jalur lain.
_AUDIO_HELPERS = {
    "audio": {"proc": None, "restarts": 0},
    "mic": {"proc": None, "restarts": 0},
}
_AUDIO_HELPER_LOCK = threading.Lock()


def _start_audio_helper():
    for kind in ("mic", "audio"):
        _start_one_helper(kind)


def _start_one_helper(kind):
    state = _AUDIO_HELPERS[kind]
    with _AUDIO_HELPER_LOCK:
        proc = state["proc"]
        if proc is not None and proc.poll() is None:
            return
        try:
            proc = subprocess.Popen(
                [sys.executable, os.path.abspath(__file__),
                 "--audio-helper", kind],
                stdout=subprocess.PIPE, stderr=None)
        except Exception as exc:  # noqa: BLE001
            print(f"[audio-helper:{kind}] gagal start: {exc}",
                  flush=True)
            return
        state["proc"] = proc
        print(f"[audio-helper:{kind}] proses capture start",
              flush=True)
        threading.Thread(target=_audio_helper_reader,
                         args=(kind, proc), daemon=True).start()


def _stop_audio_helper():
    procs = []
    with _AUDIO_HELPER_LOCK:
        for state in _AUDIO_HELPERS.values():
            if state["proc"] is not None:
                procs.append(state["proc"])
            state["proc"] = None
            state["restarts"] = 0
    for proc in procs:
        if proc.poll() is None:
            try:
                proc.terminate()
            except Exception:  # noqa: BLE001
                pass


def _audio_helper_reader(kind, proc):
    """Baca frame PCM dari helper: tag 1 byte + panjang 4 byte."""
    import base64
    import struct
    stream = proc.stdout
    try:
        while True:
            header = stream.read(5)
            if not header or len(header) < 5:
                break
            tag = header[:1]
            (length,) = struct.unpack(">I", header[1:5])
            if length > 1024 * 1024:
                break
            pcm = stream.read(length)
            if len(pcm) < length:
                break
            if time.time() - _VOICE_PLAYER["last_play"] < 0.35:
                continue  # anti-feedback
            mtype = "mac_audio" if tag == b"A" else "mac_mic"
            payload = {"type": mtype,
                       "data": base64.b64encode(pcm).decode("ascii")}
            for _key, sender in list(_MAC_AUDIO["senders"]):
                try:
                    sender(payload)
                except Exception:  # noqa: BLE001
                    pass
    except Exception:  # noqa: BLE001
        pass
    code = proc.poll()
    print(f"[audio-helper:{kind}] proses capture berhenti "
          f"(code={code})", flush=True)
    state = _AUDIO_HELPERS[kind]
    with _AUDIO_HELPER_LOCK:
        if state["proc"] is proc:
            state["proc"] = None
    if _MAC_AUDIO["senders"] and state["restarts"] < 3:
        state["restarts"] += 1
        print(f"[audio-helper:{kind}] restart capture "
              f"({state['restarts']}/3)…", flush=True)
        time.sleep(2)
        if _MAC_AUDIO["senders"]:
            _start_one_helper(kind)


def audio_helper_main(kind="audio"):
    """Mode --audio-helper <audio|mic>: satu jalur capture saja
    per proses, frame PCM ke stdout. Log ke stderr (masuk log
    server). Crash di sini tidak membunuh server utama maupun
    jalur suara satunya."""
    import struct
    write_lock = threading.Lock()
    out = sys.stdout.buffer

    def make_writer(tag):
        def write(pcm):
            with write_lock:
                try:
                    out.write(tag + struct.pack(">I", len(pcm)) + pcm)
                    out.flush()
                except (BrokenPipeError, OSError):
                    os._exit(0)
        return write

    if kind == "mic":
        capture = _MacMicCapture(make_writer(b"M"))
    else:
        capture = _MacAudioCapture(make_writer(b"A"))
    capture.start()
    try:
        from Foundation import NSDate, NSRunLoop
        run_loop = NSRunLoop.currentRunLoop()
        while True:
            run_loop.runUntilDate_(
                NSDate.dateWithTimeIntervalSinceNow_(0.5))
    except KeyboardInterrupt:
        pass


_TERMINAL_CWD = {"path": os.path.expanduser("~")}


def run_terminal_cmd(cmd, send_json):
    """Jalankan satu perintah shell di Mac, kirim outputnya."""
    import shlex
    cwd = _TERMINAL_CWD["path"]
    # cd persisten antar perintah.
    stripped = cmd.strip()
    if stripped == "cd" or stripped.startswith("cd "):
        target = stripped[2:].strip() or "~"
        target = os.path.expanduser(target.strip('"\''))
        if not os.path.isabs(target):
            target = os.path.normpath(os.path.join(cwd, target))
        if os.path.isdir(target):
            _TERMINAL_CWD["path"] = target
            out, code = "", 0
        else:
            out, code = f"cd: tidak ada folder: {target}", 1
        _terminal_reply(cmd, out, code, send_json)
        return
    try:
        proc = subprocess.run(
            ["/bin/zsh", "-lc", cmd], cwd=cwd,
            capture_output=True, text=True, timeout=120)
        out = (proc.stdout or "") + (proc.stderr or "")
        code = proc.returncode
    except subprocess.TimeoutExpired as exc:
        out = ((exc.stdout or b"").decode("utf-8", "replace")
               if isinstance(exc.stdout, bytes) else (exc.stdout or ""))
        out += "\n[timeout 120 detik]"
        code = 124
    except Exception as exc:  # noqa: BLE001
        out, code = f"gagal menjalankan: {exc}", 1
    if len(out) > 60000:
        out = out[:60000] + "\n…(output dipotong)"
    _terminal_reply(cmd, out, code, send_json)


def _terminal_reply(cmd, out, code, send_json):
    cwd = _TERMINAL_CWD["path"]
    send_json({"type": "terminal_out", "cmd": cmd, "output": out,
               "code": code, "cwd": cwd})
    # Tampilkan juga di jendela Terminal Mac (sekali jalan saja:
    # yang ditampilkan hasil tangkapan, bukan eksekusi kedua).
    try:
        import shlex
        text = f"$ {cmd}\n{out}"
        env = dict(os.environ)
        env["RK_TERM_TEXT"] = "printf %s " + shlex.quote(text)
        subprocess.Popen(
            ["osascript", "-e",
             'tell application "Terminal" to activate',
             "-e",
             'tell application "Terminal" to do script '
             '(system attribute "RK_TERM_TEXT")'],
            env=env, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL)
    except Exception:  # noqa: BLE001
        pass


def do_power(action):
    """lock / sleep / restart / shutdown. Returns error string or None."""
    try:
        if action == "lock":
            subprocess.run(
                ["/System/Library/CoreServices/Menu Extras/User.menu/"
                 "Contents/Resources/CGSession", "-suspend"],
                check=True, timeout=10)
        elif action == "sleep":
            subprocess.run(["pmset", "sleepnow"], check=True, timeout=10)
        elif action == "restart":
            _osascript('tell application "System Events" to restart')
        elif action == "shutdown":
            _osascript('tell application "System Events" to shut down')
        else:
            return f"unknown power action: {action}"
        return None
    except Exception as exc:  # noqa: BLE001 - report the reason to the app
        return str(exc)


def launch_app(app):
    """Activate an app by name (allowlist only). Returns error or None.

    v1.6.10: plain `activate` only brings the app forward — it does
    NOT open a window when the app has none visible, so a running app
    with closed or minimized windows looked dead from the shortcut
    (and Finder with no window showed nothing at all). The fix is
    `reopen` right after `activate`: that is the Dock-click event —
    it opens a window when the app has none visible and restores
    minimized windows, and does nothing extra when windows are
    already visible. `reopen` is best effort: `_osascript` swallows
    AppleScript errors (returns ""), so an app that does not
    implement it simply keeps the old activate-only behavior.
    v1.6.12: `reopen` alone does not reliably restore MINIMIZED
    windows, so a third step explicitly un-minimizes every window
    of the app via System Events. If the app was not running,
    `activate` launches it (its default window opens) and the
    System Events line harmlessly errors — swallowed by
    `_osascript`, as above.
    """
    if app not in ALLOWED_APPS:
        return f"app not allowed: {app}"
    try:
        _osascript(f'tell application "{app}" to activate')
        _osascript(f'tell application "{app}" to reopen')
        _osascript(
            f'tell application "System Events" to tell process "{app}" '
            f'to set minimized of every window to false')
        return None
    except Exception as exc:  # noqa: BLE001 - report the reason to the app
        return str(exc)


# v1.6.11: processes the kill-front shortcut must never touch —
# killing one of these would break the session instead of an app
# (loginwindow = forced logout, WindowServer = dead display).
_NEVER_KILL = {"loginwindow", "WindowServer", "Dock", "SystemUIServer"}


def kill_front_app():
    """Force-quit the frontmost app (SIGKILL, like Force Quit).

    The server finds the frontmost app itself, so the client never
    sends a process name — a shortcut tap can only ever kill the app
    the user is looking at. Returns (app_name, error).
    """
    name = _osascript(
        'tell application "System Events" to get name of first '
        'application process whose frontmost is true')
    if not name:
        return None, "no frontmost app"
    if name in _NEVER_KILL:
        return None, f"refusing to kill {name}"
    try:
        res = subprocess.run(["pkill", "-9", "-x", name], timeout=10)
        if res.returncode != 0:
            return None, f"could not kill {name} (not found)"
        return name, None
    except Exception as exc:  # noqa: BLE001 - report the reason to the app
        return None, str(exc)


def read_mac_clipboard():
    """Read the Mac pasteboard (plain text). Returns (text, error)."""
    try:
        out = subprocess.run(["pbpaste"], capture_output=True, timeout=10)
        return out.stdout.decode("utf-8", errors="replace"), None
    except Exception as exc:  # noqa: BLE001 - report the reason to the app
        return "", str(exc)


def _parse_app_track(raw):
    """Parse a 'Source§state§title§artist§album§lyrics' line, or None."""
    if not raw:
        return None
    parts = raw.split("§")
    if len(parts) < 6:
        return None
    return {
        "source": parts[0], "state": parts[1], "title": parts[2],
        "artist": parts[3], "album": parts[4], "lyrics": parts[5],
        "subtitle": "",
    }


def _query_mpv():
    """mpv via its JSON IPC socket (needs: mpv --input-ipc-server=/tmp/mpvsocket).
    Returns title + the CURRENT subtitle line (sub-text), or None."""
    if not os.path.exists(MPV_SOCKET):
        return None
    try:
        import socket as _socket
        sock = _socket.socket(_socket.AF_UNIX, _socket.SOCK_STREAM)
        sock.settimeout(1.0)
        sock.connect(MPV_SOCKET)
        f = sock.makefile("rw", encoding="utf-8", newline="\n")
        props = {}
        for name in ("media-title", "pause", "sub-text"):
            f.write(json.dumps({"command": ["get_property", name]}) + "\n")
            f.flush()
            line = f.readline()
            try:
                props[name] = json.loads(line).get("data")
            except (json.JSONDecodeError, AttributeError):
                props[name] = None
        sock.close()
        title = props.get("media-title")
        if not title:
            return None
        return {
            "source": "mpv", "state": "paused" if props.get("pause") else "playing",
            "title": str(title), "artist": "", "album": "",
            "lyrics": "", "subtitle": str(props.get("sub-text") or ""),
        }
    except (OSError, ValueError):
        return None


def _query_browser_tab(script):
    """YouTube / YouTube Music from the front browser tab title.
    State cannot be detected from a tab title, so it is reported as
    playing whenever a video/music tab is frontmost."""
    title = _osascript(script)
    if not title:
        return None
    for suffix, source in ((" - YouTube Music", "YouTube Music"),
                           (" - YouTube", "YouTube")):
        if title.endswith(suffix):
            core = title[: -len(suffix)]
            parts = core.split(" - ")
            if source == "YouTube Music" and len(parts) >= 2:
                song, artist = parts[0], " - ".join(parts[1:])
            else:
                song, artist = core, ""
            return {
                "source": source, "state": "playing", "title": song,
                "artist": artist, "album": "", "lyrics": "", "subtitle": "",
            }
    return None


def _query_quicktime():
    raw = _osascript(_QUICKTIME_SCRIPT)
    if not raw or "§" not in raw:
        return None
    name, playing = raw.split("§", 1)
    if not name:
        return None
    return {
        "source": "QuickTime", "state": "playing" if playing == "true" else "paused",
        "title": name, "artist": "", "album": "", "lyrics": "", "subtitle": "",
    }


def query_now_playing():
    """Return a now_playing dict, or None when nothing is playing.
    Priority: the first source whose state is 'playing' wins; if
    everything is only paused, the first paused source is reported
    so the Touch Bar still shows what is loaded."""
    if not HAS_OSASCRIPT and not os.path.exists(MPV_SOCKET):
        return None
    paused_fallback = None
    candidates = []
    if HAS_OSASCRIPT:
        for script in (_MUSIC_SCRIPT, _SPOTIFY_SCRIPT):
            candidates.append(_parse_app_track(_osascript(script)))
        candidates.append(_query_quicktime())
        candidates.append(_query_browser_tab(_SAFARI_TAB_SCRIPT))
        candidates.append(_query_browser_tab(_CHROME_TAB_SCRIPT))
    candidates.append(_query_mpv())
    for cand in candidates:
        if not cand:
            continue
        if cand["state"] == "playing":
            return cand
        if paused_fallback is None and cand["state"] == "paused":
            paused_fallback = cand
    return paused_fallback


def now_playing_loop(conn, send_lock, stop_event):
    """Push now_playing to one client every 4s, only when it changed."""
    last = None
    while not stop_event.is_set():
        np = query_now_playing()
        payload = {"type": "now_playing", "state": "stopped"}
        if np:
            payload.update(np)
        line = json.dumps(payload, ensure_ascii=False)
        if line != last:
            try:
                with send_lock:
                    conn.sendall(line.encode("utf-8") + b"\n")
                last = line
            except OSError:
                break
        stop_event.wait(4)


def clipboard_sync_loop(conn, send_lock, stop_event, state):
    """v1.6.14: push the Mac pasteboard to one client whenever it
    changes — but ONLY while that client asked for auto-sync (the
    toggle in the app's Setup tab). Polls pbpaste every 2s and sends
    only non-empty changes, so an empty Mac clipboard never wipes
    the iPhone clipboard; texts over 256 KB are skipped (a huge
    copy would stall the socket). Mirrors now_playing_loop.
    v1.6.15: the last-sent text lives in state["last"] (not a
    closure local) so the clipboard_set handler can update it —
    otherwise a text the iPhone just pushed to the Mac would be
    echoed straight back to that same iPhone."""
    while not stop_event.is_set():
        if state.get("enabled"):
            # v1.10.0: a file copy on the Mac is not text — pbpaste
            # can return the file path, and pushing that would wipe
            # a file the iPhone just received. Skip while files are
            # on the pasteboard (manual Ambil File handles those).
            if mac_pasteboard_has_files():
                text, err = read_mac_clipboard()
                if err is None:
                    state["last"] = text
                stop_event.wait(2)
                continue
            text, err = read_mac_clipboard()
            if err is None and text and text != state.get("last"):
                if len(text.encode("utf-8")) <= 256 * 1024:
                    try:
                        with send_lock:
                            conn.sendall((json.dumps(
                                {"type": "clipboard", "text": text},
                                ensure_ascii=False) + "\n").encode("utf-8"))
                        state["last"] = text
                    except OSError:
                        break
                else:
                    print("[clipboard] skip sync: text over 256 KB", flush=True)
                    state["last"] = text
            elif err is None and not text:
                state["last"] = ""
        stop_event.wait(2)


def set_mac_clipboard(text):
    """v1.6.15: write text to the Mac pasteboard (pbcopy). Returns
    an error string, or None on success."""
    try:
        proc = subprocess.run(["pbcopy"], input=text.encode("utf-8"),
                              capture_output=True, timeout=10)
        if proc.returncode != 0:
            return f"pbcopy exit {proc.returncode}"
        return None
    except Exception as exc:  # noqa: BLE001 - report the reason to the app
        return str(exc)


# --- v1.10.0: manual file/photo clipboard (both directions) ---------------
# The app's "Kirim File" / "Ambil File" buttons move files and photos
# between the iPhone pasteboard and the Mac pasteboard, one explicit
# tap at a time (the user chose manual over auto-sync for files, so a
# huge copy never floods the socket by surprise). Wire format, both
# directions: file_begin {id,name,size,uti,sha256,index,count} then
# file_chunk {id,data:base64} lines (192 KB raw each), then
# file_end {id}; the receiver answers file_ack / file_error.
# 100 MB cap per file, SHA-256 verified before the pasteboard is set.

FILE_MAX_BYTES = 100 * 1024 * 1024
FILE_CHUNK_BYTES = 192 * 1024
FILE_INBOX_DIR = os.path.expanduser("~/Downloads/RemoteKey")

# Extension -> UTI for files the Mac sends to the iPhone. Anything
# unknown travels as public.data; the filename (with extension) is
# what Files on iOS mostly cares about.
EXT_TO_UTI = {
    "png": "public.png", "jpg": "public.jpeg", "jpeg": "public.jpeg",
    "heic": "public.heic", "heif": "public.heif", "gif": "com.compuserve.gif",
    "tiff": "public.tiff", "tif": "public.tiff", "webp": "org.webmproject.webp",
    "mp4": "public.mpeg-4", "mov": "com.apple.quicktime-movie",
    "m4v": "com.apple.m4v-video", "mp3": "public.mp3", "m4a": "com.apple.m4a-audio",
    "wav": "com.microsoft.waveform-audio", "pdf": "com.adobe.pdf",
    "txt": "public.plain-text", "md": "net.daringfireball.markdown",
    "zip": "public.zip-archive", "doc": "com.microsoft.word.doc",
    "docx": "org.openxmlformats.wordprocessingml.document",
    "xls": "com.microsoft.excel.xls",
    "xlsx": "org.openxmlformats.spreadsheetml.sheet",
    "ppt": "com.microsoft.powerpoint.ppt",
    "pptx": "org.openxmlformats.presentationml.presentation",
}
IMAGE_EXTS = {"png", "jpg", "jpeg", "heic", "heif", "gif", "tiff", "tif", "webp"}


def _pasteboard():
    from AppKit import NSPasteboard
    return NSPasteboard.generalPasteboard()


def mac_pasteboard_has_files():
    """True when the Mac pasteboard holds file URLs (Finder copy).
    The text auto-sync loop checks this: pbpaste on a file copy can
    return the file path as text, and pushing that to the iPhone
    would overwrite a just-received file on its pasteboard."""
    if not HAS_APPKIT:
        return False
    try:
        types = _pasteboard().types() or []
        return "public.file-url" in types or "NSFilenamesPboardType" in types
    except Exception:  # noqa: BLE001
        return False


def read_mac_pasteboard_files():
    """Files/images on the Mac pasteboard as [(name, path_or_None,
    data_or_None, uti)]. File URLs win; otherwise a raw image
    (screenshot copy, Preview copy) becomes one foto.* entry.
    Returns (entries, error)."""
    if not HAS_APPKIT:
        return [], "AppKit tidak tersedia di server (update server dulu)"
    try:
        import urllib.parse
        pb = _pasteboard()
        entries = []
        for item in pb.pasteboardItems() or []:
            url_str = item.stringForType_("public.file-url")
            if not url_str:
                continue
            path = urllib.parse.unquote(
                urllib.parse.urlparse(str(url_str)).path)
            if path and os.path.isfile(path):
                ext = os.path.splitext(path)[1].lstrip(".").lower()
                entries.append((os.path.basename(path), path, None,
                                EXT_TO_UTI.get(ext, "public.data")))
        if entries:
            return entries, None
        # No files — maybe a raw image on the pasteboard.
        for uti, name in (("public.png", "foto.png"),
                          ("public.jpeg", "foto.jpg"),
                          ("public.tiff", "foto.png")):
            data = pb.dataForType_(uti)
            if data is None or len(data) == 0:
                continue
            raw = bytes(data)
            if uti == "public.tiff":
                # iOS apps paste PNG far more reliably than TIFF.
                from AppKit import NSBitmapImageRep
                rep = NSBitmapImageRep.imageRepWithData_(data)
                png = rep.representationUsingType_properties_(4, None) \
                    if rep is not None else None
                if png is None:
                    continue
                raw = bytes(png)
                uti = "public.png"
            return [(name, None, raw, uti)], None
        return [], None
    except Exception as exc:  # noqa: BLE001
        return [], str(exc)


def set_mac_pasteboard_files(paths):
    """Put received files on the Mac pasteboard so Cmd+V pastes them
    (Finder gets real files; image files also carry their image
    data, so chat/document apps paste the picture). Returns an
    error string or None."""
    if not HAS_APPKIT:
        return "AppKit tidak tersedia di server (update server dulu)"
    try:
        from AppKit import NSPasteboardItem
        from Foundation import NSURL, NSData
        items = []
        for path in paths:
            item = NSPasteboardItem.alloc().init()
            url = NSURL.fileURLWithPath_(path)
            item.setString_forType_(str(url.absoluteString()),
                                    "public.file-url")
            ext = os.path.splitext(path)[1].lstrip(".").lower()
            if ext in IMAGE_EXTS:
                with open(path, "rb") as fh:
                    raw = fh.read()
                item.setData_forType_(
                    NSData.dataWithBytes_length_(raw, len(raw)),
                    EXT_TO_UTI.get(ext, "public.data"))
            items.append(item)
        pb = _pasteboard()
        pb.clearContents()
        if not pb.writeObjects_(items):
            return "gagal menulis pasteboard Mac"
        return None
    except Exception as exc:  # noqa: BLE001
        return str(exc)


def send_mac_files(send_json):
    """Answer file_get: stream every file/image on the Mac
    pasteboard to the iPhone. Runs in its own thread so the
    client's message loop (ping, keys) stays responsive."""
    import base64
    import hashlib
    import uuid
    entries, err = read_mac_pasteboard_files()
    if err:
        send_json({"type": "file_error", "message": err})
        return
    if not entries:
        send_json({"type": "file_error",
                   "message": "Clipboard Mac tidak ada file/foto — "
                              "copy dulu di Finder"})
        return
    sendable = []
    for name, path, data, uti in entries:
        size = len(data) if data is not None else os.path.getsize(path)
        if size > FILE_MAX_BYTES:
            send_json({"type": "file_error",
                       "message": f"{name} terlalu besar "
                                  f"({size // (1024 * 1024)} MB, "
                                  f"maks 100 MB)"})
            continue
        sendable.append((name, path, data, uti, size))
    for index, (name, path, data, uti, size) in enumerate(sendable):
        fid = uuid.uuid4().hex
        digest = hashlib.sha256()
        if data is not None:
            digest.update(data)
        else:
            with open(path, "rb") as fh:
                for block in iter(lambda: fh.read(1024 * 1024), b""):
                    digest.update(block)
        send_json({"type": "file_begin", "id": fid, "name": name,
                   "size": size, "uti": uti,
                   "sha256": digest.hexdigest(),
                   "index": index, "count": len(sendable)})
        if data is not None:
            blocks = [data[i:i + FILE_CHUNK_BYTES]
                      for i in range(0, len(data), FILE_CHUNK_BYTES)]
            for block in blocks:
                send_json({"type": "file_chunk", "id": fid,
                           "data": base64.b64encode(block).decode()})
        else:
            with open(path, "rb") as fh:
                for block in iter(lambda: fh.read(FILE_CHUNK_BYTES), b""):
                    send_json({"type": "file_chunk", "id": fid,
                               "data": base64.b64encode(block).decode()})
        send_json({"type": "file_end", "id": fid})
        print(f"[file] sent {name} ({size} bytes) to iPhone", flush=True)


def _safe_inbox_path(name):
    """Destination for a received file: ~/Downloads/RemoteKey with
    the sender's basename (never a path), de-duplicated."""
    base = os.path.basename(str(name)).strip() or "file"
    base = base.replace("/", "_").replace("\\", "_")
    if base in (".", ".."):
        base = "file"
    os.makedirs(FILE_INBOX_DIR, exist_ok=True)
    stem, ext = os.path.splitext(base)
    candidate = os.path.join(FILE_INBOX_DIR, base)
    n = 1
    while os.path.exists(candidate):
        candidate = os.path.join(FILE_INBOX_DIR, f"{stem}-{n}{ext}")
        n += 1
    return candidate


def handle_client(conn, addr, injector, saved_token, pair_code):
    print(f"[+] client {addr}")
    # v1.6.7: disable Nagle — small trackpad moves must not wait for
    # the delayed-ACK timer; without this the cursor trails the finger.
    try:
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    except OSError:
        pass
    with STATS_LOCK:
        SERVER_STATS["clients"] += 1
    f = conn.makefile("r", encoding="utf-8", newline="\n")
    authed = False
    send_lock = threading.Lock()
    stop_event = threading.Event()
    poller_started = False
    # v1.6.14: per-client auto-sync flag — the app sets it with
    # {"type":"clipboard_sync","enabled":...}; forgotten on disconnect.
    # v1.6.15: "last" is the last Mac clipboard text pushed to this
    # client (or set by it via clipboard_set) — the echo guard.
    clipboard_state = {"enabled": False, "last": None}
    # v1.12.0: live screen stream for this client (web relay
    # viewers); toggled with {"type":"screen_stream","on":...}.
    stream_state = {"enabled": False, "fps": 10}
    # v1.10.0: incoming file transfers from the iPhone, by id.
    # "batch" collects finished paths until the last file of a
    # multi-file copy lands, then the pasteboard is set once.
    incoming_files = {}
    file_batch = {"paths": [], "expected": 0}
    # v1.6.6: one-line JSON replies (ack / debug_status).
    def send_json(obj):
        with send_lock:
            conn.sendall((json.dumps(obj) + "\n").encode())
    try:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                continue
            mtype = msg.get("type")

            if not authed:
                if mtype == "hello" and saved_token and msg.get("token") == saved_token:
                    authed = True
                    conn.sendall(b'{"type":"welcome"}\n')
                    continue
                # PLUG-AND-PLAY (USB only): a client arriving from the USB
                # tethering subnet (172.20.10.x) is physically cabled in,
                # so possession of the cable IS the trust proof — exactly
                # like plugging in a real USB keyboard. Applies even when
                # a token already exists (v1.6.20: the keyboard extension
                # cannot read the App Group if sideload signing stripped
                # it, so it arrives without a token — the cable is still
                # proof enough). WiFi clients NEVER get this: they still
                # need the pairing code below.
                client_ip = addr[0] if addr else ""
                if mtype == "hello" and client_ip.startswith("172.20.10."):
                    authed = True
                    if not saved_token:
                        token = secrets.token_hex(16)
                        save_token(token)
                        conn.sendall(
                            json.dumps({"type": "welcome", "token": token}).encode() + b"\n"
                        )
                        print(f"[+] auto-paired via USB cable ({client_ip}), token saved")
                    else:
                        conn.sendall(b'{"type":"welcome"}\n')
                        print(f"[+] USB client trusted via cable ({client_ip})")
                    continue
                if mtype == "hello" and not saved_token:
                    conn.sendall(b'{"type":"need_code"}\n')
                    continue
                if mtype == "pair" and str(msg.get("code")) == str(pair_code):
                    token = secrets.token_hex(16)
                    save_token(token)
                    authed = True
                    conn.sendall(
                        json.dumps({"type": "welcome", "token": token}).encode() + b"\n"
                    )
                    print("[+] paired new device, token saved")
                    continue
                if mtype == "hello" and saved_token:
                    conn.sendall(b'{"type":"need_code"}\n')
                    continue
                # v1.8.3: ignore instead of closing — the app used to
                # poll text_focus every 2s while waiting for the
                # pairing code, and closing here dropped the socket
                # before the user could finish typing 6 digits (the
                # pairing screen kept vanishing every ~2s). The app
                # also stops polling while unpaired now, so this is
                # just the safety net. The error reply is kept: the
                # app only shows it as status text, it never
                # disconnects on it.
                conn.sendall(b'{"type":"error","message":"not paired"}\n')
                continue

            # Touch Bar: once authed, start pushing Now Playing to
            # this client (Music app, fallback Spotify), every 4s.
            # v1.6.14: same pattern for clipboard auto-sync — the loop
            # itself checks the per-client flag, so it costs nothing
            # while sync is off.
            if authed and not poller_started:
                poller_started = True
                threading.Thread(target=now_playing_loop,
                                 args=(conn, send_lock, stop_event),
                                 daemon=True).start()
                threading.Thread(target=clipboard_sync_loop,
                                 args=(conn, send_lock, stop_event,
                                       clipboard_state),
                                 daemon=True).start()
                threading.Thread(target=screen_stream_loop,
                                 args=(conn, send_lock, stop_event,
                                       stream_state),
                                 daemon=True).start()

            # v1.6.6: count every message + log the interesting ones,
            # so /tmp/remotekey.log shows whether keystrokes arrive.
            with STATS_LOCK:
                SERVER_STATS["messages"] += 1
                SERVER_STATS["last_message"] = (
                    f"{mtype} {time.strftime('%H:%M:%S')}")
            if mtype not in ("mouse_move", "scroll", "ping", "file_chunk",
                             "voice"):
                print(f"[msg] {mtype} from {addr[0]}", flush=True)

            if mtype == "key":
                code = msg.get("code")
                if isinstance(code, str):
                    code = KEYCODES.get(code.lower())
                if code is not None:
                    injector.key(int(code), bool(msg.get("down", True)), msg.get("mods", []))
                    with STATS_LOCK:
                        SERVER_STATS["keys"] += 1
                    # v1.6.6: ack — the app's Debug tab counts these to
                    # prove the keystroke reached the server.
                    send_json({"type": "ack", "for": "key", "code": code,
                               "down": bool(msg.get("down", True))})
            elif mtype == "media":
                # v1.6.7: {"type":"media","name":"volumeup"} — a real
                # macOS media key via NSSystemDefined (see Injector).
                # Always ack (with "error" when nothing was posted):
                # silence looks like an old server not responding.
                name = str(msg.get("name", ""))
                ok = injector.media_key(name)
                with STATS_LOCK:
                    if ok:
                        SERVER_STATS["keys"] += 1
                ack = {"type": "ack", "for": "media", "name": name}
                if not ok:
                    ack["error"] = "appkit-missing"
                send_json(ack)
            elif mtype == "mouse_move":
                injector.mouse_move_relative(int(msg.get("dx", 0)), int(msg.get("dy", 0)))
                with STATS_LOCK:
                    SERVER_STATS["mouse"] += 1
            elif mtype == "click":
                injector.click(msg.get("button", "left"), msg.get("action", "tap"))
                with STATS_LOCK:
                    SERVER_STATS["clicks"] += 1
                send_json({"type": "ack", "for": "click",
                           "button": msg.get("button", "left"),
                           "action": msg.get("action", "tap")})
            elif mtype == "screen_tap":
                # v1.6.8: tap on the iPhone screenshot -> click on the Mac.
                fx = max(0.0, min(1.0, float(msg.get("x", 0))))
                fy = max(0.0, min(1.0, float(msg.get("y", 0))))
                injector.screen_tap(fx, fy, str(msg.get("button", "left")))
                with STATS_LOCK:
                    SERVER_STATS["clicks"] += 1
                send_json({"type": "ack", "for": "screen_tap", "x": fx, "y": fy})
            elif mtype == "screen_move":
                # v1.6.8: drag on the iPhone screenshot -> move the cursor.
                fx = max(0.0, min(1.0, float(msg.get("x", 0))))
                fy = max(0.0, min(1.0, float(msg.get("y", 0))))
                injector.screen_move(fx, fy)
                with STATS_LOCK:
                    SERVER_STATS["mouse"] += 1
            elif mtype == "scroll":
                injector.scroll(int(msg.get("dx", 0)), int(msg.get("dy", 0)))
            elif mtype == "text":
                text = str(msg.get("text", ""))
                injector.type_text(text)
                with STATS_LOCK:
                    SERVER_STATS["texts"] += 1
                send_json({"type": "ack", "for": "text", "chars": len(text)})
            elif mtype == "debug":
                # v1.6.6: {"type":"debug","cmd":"status"} — the app's
                # Debug tab asks for this. Answers whether THIS process
                # may inject input at all (Accessibility), plus the
                # counters above. No input is ever posted for it.
                if msg.get("cmd") == "status":
                    with STATS_LOCK:
                        snap = dict(SERVER_STATS)
                    send_json({
                        "type": "debug_status",
                        "accessibility": check_accessibility(),
                        "quartz": HAS_QUARTZ,
                        "pid": os.getpid(),
                        "uptime": int(time.time() - SERVER_STARTED),
                        "messages": snap["messages"],
                        "keys": snap["keys"],
                        "texts": snap["texts"],
                        "clicks": snap["clicks"],
                        "mouse": snap["mouse"],
                        "clients": snap["clients"],
                        "last_message": snap["last_message"],
                    })
            elif mtype == "text_focus":
                # v1.6.17: {"type":"text_focus"} — the app polls this
                # every 2s while connected so the Ketik/Layar tabs can
                # show (and gate on) whether the Mac is actually in a
                # text field. No input is posted for it.
                focused, app, role = mac_text_focus()
                send_json({"type": "text_focus", "focused": focused,
                           "app": app, "role": role})
            elif mtype == "ping":
                # v1.6.4: heartbeat — keeps idle sockets alive through
                # routers/APs that drop them; app sends one every 15s.
                with send_lock:
                    conn.sendall(b'{"type":"pong"}\n')
            elif mtype == "release_all":
                injector.release_all()
            elif mtype == "screenshot":
                # v1.6.0: capture the Mac display and send it back as
                # one base64 JPEG line (the app displays it in the
                # Layar tab). The app reads lines of any length.
                data, err = take_screenshot()
                payload = ({"type": "screenshot", "data": data}
                           if data else
                           {"type": "screenshot",
                            "error": err or "gagal ambil screenshot"})
                with send_lock:
                    conn.sendall((json.dumps(payload) + "\n").encode())
            elif mtype == "screen_stream":
                # v1.12.0: live video-like screen stream (web relay).
                stream_state["enabled"] = bool(msg.get("on"))
                if msg.get("fps"):
                    stream_state["fps"] = msg["fps"]
                print(f"[stream] {'ON' if stream_state['enabled'] else 'OFF'}"
                      f" fps={stream_state['fps']}", flush=True)
                # v1.13.0: audio sistem Mac mengikuti penonton.
                set_mac_audio_enabled(id(conn),
                                      stream_state["enabled"],
                                      send_json)
            elif mtype == "terminal_cmd":
                # v1.16.0: terminal dari HP/web (login saja, relay
                # yang menegakkan). Perintah jalan di Mac ini,
                # output balik ke pengirim, dan perintah+output
                # juga ditampilkan di jendela Terminal Mac.
                cmd = str(msg.get("cmd", ""))[:4000]
                if cmd.strip():
                    threading.Thread(
                        target=run_terminal_cmd,
                        args=(cmd, send_json), daemon=True).start()
            elif mtype == "voice":
                # v1.13.0: suara dari halaman web -> speaker Mac.
                if isinstance(msg.get("data"), str):
                    play_voice_chunk(msg["data"])
            elif mtype == "power":
                # v1.6.0: lock / sleep / restart / shutdown the Mac.
                err = do_power(str(msg.get("action", "")))
                if err:
                    with send_lock:
                        conn.sendall(
                            (json.dumps({"type": "error",
                                        "message": err}) + "\n").encode())
            elif mtype == "launch":
                # v1.6.0: activate an app (allowlist only).
                err = launch_app(str(msg.get("app", "")))
                if err:
                    with send_lock:
                        conn.sendall(
                            (json.dumps({"type": "error",
                                        "message": err}) + "\n").encode())
            elif mtype == "kill_front":
                # v1.6.11: force-quit the frontmost app (SIGKILL).
                name, err = kill_front_app()
                if err:
                    with send_lock:
                        conn.sendall(
                            (json.dumps({"type": "error",
                                        "message": err}) + "\n").encode())
                else:
                    with send_lock:
                        conn.sendall(
                            (json.dumps({"type": "ack", "for": "kill_front",
                                        "app": name}) + "\n").encode())
            elif mtype == "clipboard_set":
                # v1.6.15: {"type":"clipboard_set","text":"..."} — the
                # iPhone pushes its clipboard to the Mac (auto-sync
                # iPhone -> Mac). The Mac pasteboard is set via pbcopy,
                # so Cmd+V on the Mac pastes it — no typing involved.
                # Updates state["last"] so the sync loop does not echo
                # the same text back to the iPhone that sent it.
                text = msg.get("text", "")
                if not isinstance(text, str):
                    text = ""
                if len(text.encode("utf-8")) > 256 * 1024:
                    send_json({"type": "error",
                               "message": "clipboard text over 256 KB"})
                else:
                    err = set_mac_clipboard(text)
                    if err is None:
                        clipboard_state["last"] = text
                        send_json({"type": "ack", "for": "clipboard_set"})
                    else:
                        send_json({"type": "error", "message": err})
            elif mtype == "clipboard_sync":
                # v1.6.14: {"type":"clipboard_sync","enabled":true/false}
                # — the iPhone asks the server to push Mac clipboard
                # changes automatically (no more tapping Ambil), or to
                # stop. Per-client; forgotten on disconnect, so the app
                # re-sends its saved preference after every welcome.
                clipboard_state["enabled"] = bool(msg.get("enabled", False))
                print(f"[clipboard] auto-sync "
                      f"{'ON' if clipboard_state['enabled'] else 'OFF'} "
                      f"for {addr[0]}", flush=True)
            elif mtype == "clipboard_get":
                # v1.6.0: read the Mac pasteboard, send it to the iPhone.
                text, err = read_mac_clipboard()
                payload = ({"type": "clipboard", "text": text}
                           if err is None else
                           {"type": "clipboard", "text": "", "error": err})
                with send_lock:
                    conn.sendall((json.dumps(payload) + "\n").encode())
            elif mtype == "file_get":
                # v1.10.0: "Ambil File" — stream the Mac pasteboard's
                # files/image to the iPhone (own thread, see
                # send_mac_files).
                threading.Thread(target=send_mac_files,
                                 args=(send_json,), daemon=True).start()
            elif mtype == "file_begin":
                # v1.10.0: "Kirim File" from the iPhone starts here.
                import hashlib
                fid = str(msg.get("id", ""))
                size = int(msg.get("size", 0))
                if size > FILE_MAX_BYTES:
                    send_json({"type": "file_error", "id": fid,
                               "message": "file terlalu besar "
                                          "(maks 100 MB)"})
                    continue
                path = _safe_inbox_path(msg.get("name", "file"))
                incoming_files[fid] = {
                    "name": os.path.basename(path), "path": path,
                    "size": size, "sha256": str(msg.get("sha256", "")),
                    "received": 0, "hash": hashlib.sha256(),
                    "fh": open(path, "wb"),
                    "index": int(msg.get("index", 0)),
                    "count": int(msg.get("count", 1)),
                }
                if incoming_files[fid]["index"] == 0:
                    file_batch = {"paths": [],
                                  "expected": incoming_files[fid]["count"]}
            elif mtype == "file_chunk":
                import base64
                entry = incoming_files.get(str(msg.get("id", "")))
                if entry is not None:
                    try:
                        raw = base64.b64decode(msg.get("data", ""))
                    except Exception:  # noqa: BLE001
                        raw = b""
                    entry["fh"].write(raw)
                    entry["hash"].update(raw)
                    entry["received"] += len(raw)
            elif mtype == "file_end":
                fid = str(msg.get("id", ""))
                entry = incoming_files.pop(fid, None)
                if entry is None:
                    continue
                entry["fh"].close()
                ok = (entry["received"] == entry["size"]
                      and entry["hash"].hexdigest() == entry["sha256"])
                if not ok:
                    try:
                        os.remove(entry["path"])
                    except OSError:
                        pass
                    send_json({"type": "file_error", "id": fid,
                               "message": f"{entry['name']} rusak di "
                                          f"jalan (hash tidak cocok)"})
                    continue
                file_batch["paths"].append(entry["path"])
                print(f"[file] received {entry['name']} "
                      f"({entry['size']} bytes) from iPhone",
                      flush=True)
                if len(file_batch["paths"]) >= file_batch["expected"]:
                    err = set_mac_pasteboard_files(file_batch["paths"])
                    file_batch = {"paths": [], "expected": 0}
                    if err:
                        send_json({"type": "file_error", "id": fid,
                                   "message": err})
                        continue
                send_json({"type": "file_ack", "id": fid,
                           "name": entry["name"]})
            elif mtype in ("file_ack", "file_error"):
                # v1.10.0: the iPhone confirming a Mac -> iPhone file
                # landed (or not). Nothing to do but log it.
                print(f"[file] {mtype} from iPhone: "
                      f"{msg.get('name') or msg.get('message') or ''}",
                      flush=True)
    except (ConnectionResetError, BrokenPipeError, OSError):
        pass
    finally:
        stop_event.set()
        set_mac_audio_enabled(id(conn), False, send_json)
        for entry in incoming_files.values():
            try:
                entry["fh"].close()
            except Exception:  # noqa: BLE001
                pass
        with STATS_LOCK:
            SERVER_STATS["clients"] -= 1
        injector.release_all()
        try:
            conn.close()
        except OSError:
            pass
        print(f"[-] client {addr} disconnected")


def start_bonjour():
    """Advertise _remotekey._tcp via macOS dns-sd so the iPhone app finds
    the laptop on WiFi with zero IP typing. Best effort: if dns-sd is
    missing, manual IP still works."""
    try:
        import subprocess
        proc = subprocess.Popen(
            ["dns-sd", "-R", "RemoteKey", "_remotekey._tcp", "local", "8899"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        print("[bonjour] advertising RemoteKey._remotekey._tcp (WiFi auto-discovery)")
        return proc
    except Exception as exc:  # noqa: BLE001
        print(f"[bonjour] unavailable ({exc}); use manual IP on WiFi")
        return None


def load_or_create_pair_code():
    """Kode pairing 6 digit yang PERSISTEN sampai pairing berhasil.

    Dulu kode diacak tiap server start — jadi kode yang tampil di
    Terminal belum tentu kode yang dipakai server yang sedang jalan
    (installer menjalankan server 2x: LaunchAgent + foreground; yang
    foreground crash "Address already in use" tapi sempat mencetak
    kodenya sendiri, yang TIDAK VALID). Sekarang kode disimpan di file
    dan dipakai ulang di semua restart sampai pairing berhasil; setelah
    token tersimpan, kode tidak lagi dicetak/dibutuhkan.
    """
    try:
        with open(PAIR_CODE_PATH) as f:
            code = f.read().strip()
            if len(code) == 6 and code.isdigit():
                return code
    except OSError:
        pass
    code = f"{random.randint(0, 999999):06d}"
    try:
        with open(PAIR_CODE_PATH, "w") as f:
            f.write(code)
    except OSError:
        pass
    return code


# --- v1.11.0: web relay bridge (kontrol Mac via browser/VPS) -----------
# The Mac dials OUT to the relay (relay/server.js on the VPS, path
# /rk/, separate from CamMonitor) and bridges it to this server's
# own local protocol socket — so the web UI gets every feature the
# app has, with zero dispatch changes, and no port forwarding.
# Config: ~/.remote-key-relay.json {"url": "wss://.../rk/ws",
# "token": "<Mac token from the relay's CREDENTIALS.txt>"}.
# No config file = relay off, WiFi/USB behaviour unchanged.
# Access model lives in the relay: not logged in = read-only
# (screen only, control messages dropped there); logged in = full
# control. This bridge just carries lines both ways.

RELAY_CONFIG_PATH = os.path.expanduser("~/.remote-key-relay.json")


def _relay_bridge_once(url, token):
    """One relay session: WSS to the relay <-> TCP to ourselves."""
    import websocket  # websocket-client (requirements.txt)
    ws = websocket.create_connection(url, timeout=15)
    ws.send(json.dumps({"type": "relay_hello", "role": "mac",
                        "token": token}))
    local = socket.create_connection(("127.0.0.1", PORT), timeout=10)
    # Authenticate to our own server with the saved pairing token,
    # exactly like the app does after pairing.
    saved = load_token()
    hello = {"type": "hello"}
    if saved:
        hello["token"] = saved
    local.sendall((json.dumps(hello) + "\n").encode())
    print("[relay] tersambung ke relay web", flush=True)
    stop = threading.Event()

    def local_to_ws():
        buf = b""
        try:
            while not stop.is_set():
                data = local.recv(65536)
                if not data:
                    break
                buf += data
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    if line.strip():
                        ws.send(line.decode("utf-8", errors="replace"))
        except Exception:  # noqa: BLE001
            pass
        stop.set()

    threading.Thread(target=local_to_ws, daemon=True).start()

    def ping_loop():
        # v1.12.0: proactive keep-alive. Without it the relay
        # connection dropped every ~30s while idle (observed in
        # the VPS log on the first live test).
        while not stop.is_set():
            time.sleep(15)
            try:
                ws.ping()
            except Exception:  # noqa: BLE001
                stop.set()
                return

    threading.Thread(target=ping_loop, daemon=True).start()
    try:
        ws.settimeout(45)
        while not stop.is_set():
            try:
                msg = ws.recv()
            except websocket.WebSocketTimeoutException:
                ws.ping()
                continue
            if not msg:
                break
            if isinstance(msg, bytes):
                msg = msg.decode("utf-8", errors="replace")
            # Relay bookkeeping stays here; protocol lines go to
            # the local server untouched.
            try:
                parsed = json.loads(msg)
                if parsed.get("type") == "relay_welcome":
                    continue
                if parsed.get("type") == "relay_viewers":
                    # v1.12.0: someone is watching the web page ->
                    # start the live stream; nobody -> stop it, so
                    # an unwatched Mac captures nothing.
                    count = int(parsed.get("count", 0))
                    local.sendall((json.dumps(
                        {"type": "screen_stream", "on": count > 0,
                         "fps": 10}) + "\n").encode())
                    continue
            except (json.JSONDecodeError, AttributeError, ValueError):
                continue
            local.sendall((msg.strip() + "\n").encode())
    finally:
        stop.set()
        for closer in (ws.close, local.close):
            try:
                closer()
            except Exception:  # noqa: BLE001
                pass


def relay_bridge_loop():
    """Keep the relay connection up (reconnect with backoff).
    Silent no-op when there is no relay config."""
    try:
        with open(RELAY_CONFIG_PATH) as fh:
            cfg = json.load(fh)
        url, token = cfg["url"], cfg["token"]
    except (OSError, ValueError, KeyError, TypeError):
        return
    print(f"[relay] config ketemu, menyambung ke {url}", flush=True)
    delay = 5
    while True:
        try:
            _relay_bridge_once(url, token)
            delay = 5
        except Exception as exc:  # noqa: BLE001
            print(f"[relay] putus/gagal: {exc}", flush=True)
        time.sleep(delay)
        delay = min(delay * 2, 60)


def main():
    injector = Injector()
    saved_token = load_token()
    pair_code = load_or_create_pair_code()
    bonjour = start_bonjour()
    print("RemoteKey server — port 8899 (WiFi + USB tethering)")
    print("Listening on 0.0.0.0:8899")
    print("Plug-and-play: colok kabel USB + buka app = langsung jalan (auto-pair via kabel).")
    print("WiFi pertama kali tetap butuh kode pairing di bawah, setelah itu otomatis.")
    if saved_token:
        print("Paired device exists (token file present).")
    else:
        print(f"PAIRING CODE (enter this once in the iPhone app): {pair_code}")
    print("Give this app Accessibility + Input Monitoring permission, or injection is blocked.")
    # v1.6.6: say OUT LOUD whether injection can work at all — the
    # #1 cause of "connected but typing does nothing" is a missing
    # Accessibility grant for THIS python process.
    acc = check_accessibility()
    if acc is True:
        print("[izin] Accessibility: OK — injeksi keyboard/mouse akan jalan.", flush=True)
    elif acc is False:
        print("[izin] Accessibility: BELUM DIBERIKAN untuk proses ini — "
              "keyboard/mouse TIDAK akan jalan sampai diizinkan.", flush=True)
        print("[izin] System Settings > Privacy & Security > Accessibility "
              "+ Input Monitoring: tambahkan python3 yang menjalankan server ini.", flush=True)
    ips = local_ips()
    if ips:
        print("IP Mac (mode WiFi di app): " + ", ".join(ips), flush=True)
    print("Debug: buka tab Debug di app — status server + log pesan ada di sana.", flush=True)
    print("Press Ctrl-C to stop.")

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    # v1.6.7: disable Nagle on the listener too (accepted sockets get
    # it in handle_client); trackpad moves go out immediately.
    srv.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    srv.bind((HOST, PORT))
    srv.listen(5)
    # v1.11.0: web relay bridge (no-op without ~/.remote-key-relay.json).
    threading.Thread(target=relay_bridge_loop, daemon=True).start()
    try:
        while True:
            conn, addr = srv.accept()
            # Re-read token each connection: pairing may have just happened.
            threading.Thread(
                target=handle_client,
                args=(conn, addr, injector, load_token(), pair_code),
                daemon=True,
            ).start()
    except KeyboardInterrupt:
        injector.release_all()
        if bonjour is not None:
            bonjour.terminate()
        print("\nStopped.")


if __name__ == "__main__":
    if "--audio-helper" in sys.argv:
        idx = sys.argv.index("--audio-helper")
        kind = sys.argv[idx + 1] if idx + 1 < len(sys.argv) else "audio"
        audio_helper_main(kind if kind in ("audio", "mic") else "audio")
    else:
        main()
