import Foundation

// MARK: - Transport mode (the whole point of this app: WiFi + USB in one)

enum TransportMode: String, CaseIterable, Identifiable {
    case auto = "Otomatis"
    case wifi = "WiFi"
    case usb = "USB"

    var id: String { rawValue }
}

/// One line of the wire protocol (see ../PROTOCOL.md).
/// Everything is an event, never plain text, so shortcuts, F-keys and
/// password fields all work.
enum RemoteMessage {
    case key(code: Int, down: Bool, mods: [String])
    case mouseMove(dx: Int, dy: Int)
    case click(button: String, action: String)
    case scroll(dx: Int, dy: Int)
    case releaseAll
    /// v1.1: paste clipboard text as real keystrokes on the Mac
    /// (server types it via CGEventKeyboardSetUnicodeString).
    case text(text: String)
    /// v1.6.0: screenshot layar Mac, daya, buka aplikasi, dan
    /// clipboard Mac -> iPhone.
    case screenshot
    case power(action: String)
    case launch(app: String)
    case clipboardGet
    /// v1.6.14: auto clipboard sync — app asks the server to push Mac
    /// clipboard changes by itself (or stop). The server then sends
    /// {"type":"clipboard","text":"..."} whenever pbpaste changes.
    case clipboardSync(enabled: Bool)
    /// v1.6.17: ask the server whether the Mac is currently in an
    /// editable text field (Accessibility check). The server answers
    /// {"type":"text_focus","focused":true/false/null,"app":"..."}.
    case textFocus
    /// v1.6.15: auto clipboard sync iPhone -> Mac — app pushes its
    /// clipboard to the server, which sets the Mac pasteboard
    /// (pbcopy) so Cmd+V on the Mac pastes it, no typing involved.
    case clipboardSet(text: String)
    /// v1.6.4: heartbeat — keeps idle sockets alive through routers
    /// that drop them; server replies {"type":"pong"}.
    case ping
    /// v1.6.6: diagnostics — app asks the server for its own status
    /// (Accessibility granted? message counters?); server replies
    /// {"type":"debug_status",...}. See the Debug tab.
    case debug(cmd: String)
    /// v1.6.7: real macOS media key (volume / brightness / play) —
    /// sent as {"type":"media","name":"volumeup"}; the server posts
    /// an NSSystemDefined event (plain F-key/volume keycodes do not
    /// reach the OS media-key path, esp. brightness).
    case media(name: String)
    /// v1.6.8: remote screen control — tap/drag the screenshot to
    /// click/move the Mac cursor. Fractions 0...1 of the Mac display.
    case screenTap(x: Double, y: Double, button: String)
    case screenMove(x: Double, y: Double)
    /// v1.6.11: force-quit the frontmost Mac app (SIGKILL).
    /// The server finds the frontmost app itself — the client
    /// never sends a process name.
    case killFront

    var jsonLine: String {
        let dict: [String: Any]
        switch self {
        case .key(let code, let down, let mods):
            dict = ["type": "key", "code": code, "down": down, "mods": mods]
        case .mouseMove(let dx, let dy):
            dict = ["type": "mouse_move", "dx": dx, "dy": dy]
        case .click(let button, let action):
            dict = ["type": "click", "button": button, "action": action]
        case .scroll(let dx, let dy):
            dict = ["type": "scroll", "dx": dx, "dy": dy]
        case .releaseAll:
            dict = ["type": "release_all"]
        case .text(let text):
            dict = ["type": "text", "text": text]
        case .screenshot:
            dict = ["type": "screenshot"]
        case .power(let action):
            dict = ["type": "power", "action": action]
        case .launch(let app):
            dict = ["type": "launch", "app": app]
        case .clipboardGet:
            dict = ["type": "clipboard_get"]
        case .clipboardSync(let enabled):
            dict = ["type": "clipboard_sync", "enabled": enabled]
        case .textFocus:
            dict = ["type": "text_focus"]
        case .clipboardSet(let text):
            dict = ["type": "clipboard_set", "text": text]
        case .ping:
            dict = ["type": "ping"]
        case .debug(let cmd):
            dict = ["type": "debug", "cmd": cmd]
        case .media(let name):
            dict = ["type": "media", "name": name]
        case .screenTap(let x, let y, let button):
            dict = ["type": "screen_tap", "x": x, "y": y, "button": button]
        case .screenMove(let x, let y):
            dict = ["type": "screen_move", "x": x, "y": y]
        case .killFront:
            dict = ["type": "kill_front"]
        }
        let data = try! JSONSerialization.data(withJSONObject: dict)
        return String(data: data, encoding: .utf8)! + "\n"
    }
}

// MARK: - Now Playing (Touch Bar, v1.2)

/// What the Mac is currently playing, pushed by the server.
/// `lyrics` only comes from the Music app (Spotify, YouTube and
/// browsers do not expose lyrics). `subtitle` is the current film
/// subtitle line, only from mpv (needs --input-ipc-server).
struct NowPlaying: Equatable {
    var source: String      // "Music" / "Spotify" / "YouTube" / "YouTube Music" / "mpv" / "QuickTime" / ""
    var state: String       // "playing" / "paused" / "stopped"
    var title: String
    var artist: String
    var album: String
    var lyrics: String
    var subtitle: String
}

// MARK: - macOS keycodes (same table as the Python server)

enum MacKey {
    // label -> (keycode, display)
    static let rows: [[(label: String, code: Int)]] = [
        [("esc", 53), ("F1", 122), ("F2", 120), ("F3", 99), ("F4", 118),
         ("F5", 96), ("F6", 97), ("F7", 98), ("F8", 100), ("F9", 101),
         ("F10", 109), ("F11", 103), ("F12", 111)],
        [("`", 50), ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23),
         ("6", 22), ("7", 26), ("8", 28), ("9", 25), ("0", 29), ("-", 27),
         ("=", 24), ("del", 51)],
        [("tab", 48), ("q", 12), ("w", 13), ("e", 14), ("r", 15), ("t", 17),
         ("y", 16), ("u", 32), ("i", 34), ("o", 31), ("p", 35), ("[", 33),
         ("]", 30), ("\\", 42)],
        [("caps", 57), ("a", 0), ("s", 1), ("d", 2), ("f", 3), ("g", 5),
         ("h", 4), ("j", 38), ("k", 40), ("l", 37), (";", 41), ("'", 39),
         ("return", 36)],
        [("shift", -1), ("z", 6), ("x", 7), ("c", 8), ("v", 9), ("b", 11),
         ("n", 45), ("m", 46), (",", 43), (".", 47), ("/", 44),
         ("up", 126)],
        // Baris bawah ala keyboard MacBook: fn di kiri, Cmd + Option
        // di KEDUA sisi Space, panah dalam formasi T terbalik (up di
        // atas down). "cmd2"/"alt2" hanya supaya label unik di ForEach —
        // modifiernya tetap "cmd"/"alt" yang sama.
        [("fn", -5), ("ctrl", -2), ("alt", -3), ("cmd", -4), ("space", 49),
         ("cmd2", -4), ("alt2", -3), ("left", 123), ("down", 125), ("right", 124)],
    ]

    /// Modifier keys are handled by the sticky-modifier state in
    /// KeyboardView, not sent as plain keycodes. Negative codes mark them.
    static func isModifier(code: Int) -> Bool { code < 0 }
    static func modName(code: Int) -> String {
        switch code {
        case -1: return "shift"
        case -2: return "ctrl"
        case -3: return "alt"   // Option on macOS
        case -4: return "cmd"   // Command on macOS
        case -5: return "fn"    // Fn (globe) on macOS
        default: return ""
        }
    }
}
