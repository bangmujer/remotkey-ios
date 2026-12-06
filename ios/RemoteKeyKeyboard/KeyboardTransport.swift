import Foundation
import Network

/// v1.6.18: minimal Mac client for the keyboard extension.
///
/// The extension runs in its own process and cannot use the containing
/// app's TransportManager — it keeps its own TCP connection, reading
/// the saved host + pairing token from the App Group shared defaults
/// (written by the main app on every connect). Same wire protocol as
/// the main app (see PROTOCOL.md): hello/token, text, key, text_focus.
/// v1.6.22 adds mouse_move (two-finger trackpad mode — ungated, the
/// mouse works anywhere). No screen — only typing, gated by the same
/// text-field filter as v1.6.17 (the keyboard only sends text when
/// the Mac is in an editable text field; unknown = allowed, fail-open).
final class KeyboardTransport {
    static let appGroupID = "group.com.bangmujer.remotekey"
    private static let port: NWEndpoint.Port = 8899

    private var connection: NWConnection?
    private var buffer = Data()
    private(set) var isConnected = false
    private(set) var hasPairedHost = false

    /// Last known Mac text-field state (from text_focus polls).
    /// nil = unknown yet — treated as allowed (fail-open, v1.6.17).
    private(set) var macTextFocus: Bool?
    private(set) var macFrontApp = ""
    var canTypeIntoMac: Bool { macTextFocus != false }

    /// Called on every state change (connect/disconnect/focus) so the
    /// keyboard can repaint its status pill.
    var onStateChange: (() -> Void)?

    private var savedHost: String? {
        UserDefaults(suiteName: Self.appGroupID)?.string(forKey: "remotekey.lastHost")
    }
    private var savedToken: String? {
        UserDefaults(suiteName: Self.appGroupID)?.string(forKey: "remotekey.token")
    }

    /// Connect (or reconnect) to the Mac. Lazy: called when the
    /// keyboard appears and on every key press while disconnected.
    /// If the main app never saved a host (App Group empty — e.g.
    /// sideload signing stripped it), fall back to scanning the USB
    /// tether subnet directly (v1.6.20): the server trusts any hello
    /// from 172.20.10.x, cable = trust, no token needed.
    func connect() {
        if let host = savedHost, !host.isEmpty {
            hasPairedHost = true
            startConnection(host: host, usbScan: false)
            return
        }
        startUSBScan()
    }

    /// USB fallback: try 172.20.10.2/.3/.4 in order, 1.5s each.
    private var usbScanIndex = 0
    private var usbScanWorkItem: DispatchWorkItem?

    private func startUSBScan() {
        guard connection == nil else { return }
        hasPairedHost = false
        usbScanIndex = 0
        tryNextUSBHost()
    }

    private func tryNextUSBHost() {
        let candidates = ["172.20.10.2", "172.20.10.3", "172.20.10.4"]
        guard usbScanIndex < candidates.count else {
            connection = nil
            onStateChange?()
            return
        }
        let host = candidates[usbScanIndex]
        usbScanIndex += 1
        startConnection(host: host, usbScan: true)
        // Per-attempt timeout: if this candidate never becomes ready,
        // cancel it and move to the next one. The identity check keeps
        // a stale timer from killing a newer attempt.
        let attempt = self.connection
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, let attempt = attempt,
                  !self.isConnected, self.connection === attempt else { return }
            attempt.cancel()
            self.connection = nil
            self.tryNextUSBHost()
        }
        usbScanWorkItem?.cancel()
        usbScanWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func startConnection(host: String, usbScan: Bool) {
        guard connection == nil else { return }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        let conn = NWConnection(host: NWEndpoint.Host(host), port: Self.port, using: params)
        connection = conn
        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.usbScanWorkItem?.cancel()
                self.isConnected = true
                self.hasPairedHost = true
                self.sendRaw(self.jsonLine(["type": "hello", "token": self.savedToken ?? ""]))
                self.receiveLoop()
                self.pollTextFocus()
                self.onStateChange?()
            case .failed, .cancelled:
                self.isConnected = false
                self.connection = nil
                self.onStateChange?()
                if usbScan { self.tryNextUSBHost() }
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    func disconnect() {
        usbScanWorkItem?.cancel()
        connection?.cancel()
        connection = nil
        isConnected = false
    }

    // MARK: - Send

    private func jsonLine(_ dict: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let line = String(data: data, encoding: .utf8) else { return "" }
        return line + "\n"
    }

    private func sendRaw(_ line: String) {
        guard !line.isEmpty, let conn = connection, isConnected else { return }
        conn.send(content: line.data(using: .utf8), completion: .contentProcessed { _ in })
    }

    /// Send typed text to the Mac. Gated by the text-field filter
    /// (v1.6.17): returns false and sends nothing when the Mac is
    /// known NOT to be in a text field.
    @discardableResult
    func sendText(_ text: String) -> Bool {
        guard !text.isEmpty, canTypeIntoMac else { return false }
        connect()
        sendRaw(jsonLine(["type": "text", "text": text]))
        return true
    }

    /// Send one keycode down+up (Backspace 51, Return 36). Same gate.
    @discardableResult
    func sendKey(code: Int) -> Bool {
        sendKey(code: code, mods: [])
    }

    /// Send one keycode with modifiers (v1.6.21: Cmd+Z/C/V/A for the
    /// nav page, arrows). mods use the server's names: "cmd", "shift",
    /// "alt", "ctrl", "fn". Same text-field gate as sendKey(code:).
    @discardableResult
    func sendKey(code: Int, mods: [String]) -> Bool {
        guard canTypeIntoMac else { return false }
        connect()
        sendRaw(jsonLine(["type": "key", "code": code, "down": true, "mods": mods]))
        sendRaw(jsonLine(["type": "key", "code": code, "down": false, "mods": mods]))
        return true
    }

    /// v1.6.22: relative mouse move (two-finger trackpad mode on the
    /// keyboard). NOT gated by the text-field filter — the mouse
    /// works anywhere on the Mac, not just in text fields.
    func sendMouseMove(dx: Int, dy: Int) {
        guard dx != 0 || dy != 0 else { return }
        connect()
        sendRaw(jsonLine(["type": "mouse_move", "dx": dx, "dy": dy]))
    }

    /// v1.6.21: ask the Mac for its clipboard text (one-shot, for the
    /// keyboard's 📋 paste key). The reply arrives as a "clipboard"
    /// message and is delivered via onClipboardText.
    var onClipboardText: ((String) -> Void)?

    func requestClipboard() {
        connect()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.sendRaw(self.jsonLine(["type": "clipboard_get"]))
        }
    }

    // MARK: - Receive

    /// v1.6.4 pattern (same as the main app): accumulate raw bytes,
    /// split on newline BYTES, decode each complete line.
    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, !data.isEmpty {
                self.buffer.append(data)
                while let nl = self.buffer.firstIndex(of: 0x0A) {
                    let line = self.buffer[..<nl]
                    self.buffer.removeSubrange(...nl)
                    if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        self.handleMessage(obj)
                    }
                }
            }
            if isComplete || error != nil {
                self.isConnected = false
                self.connection = nil
                self.onStateChange?()
                return
            }
            self.receiveLoop()
        }
    }

    private func handleMessage(_ obj: [String: Any]) {
        guard let type = obj["type"] as? String else { return }
        if type == "text_focus" {
            macTextFocus = obj["focused"] as? Bool
            macFrontApp = obj["app"] as? String ?? ""
            onStateChange?()
        } else if type == "clipboard" {
            // v1.6.21: one-shot reply to clipboard_get (📋 paste key).
            // Empty = Mac clipboard empty or unreadable; ignore it.
            if let text = obj["text"] as? String, !text.isEmpty {
                onClipboardText?(text)
            }
        }
        // welcome / ack / pong: nothing to do here.
    }

    /// v1.6.17: ask the server every 2s whether the Mac is in a text
    /// field — doubles as the connection keep-alive while the
    /// keyboard is open. Self-terminating when disconnected.
    private func pollTextFocus() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.sendRaw(self.jsonLine(["type": "text_focus"]))
            self.pollTextFocus()
        }
    }
}
