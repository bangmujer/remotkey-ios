import Foundation
import Network
import Combine

/// Transport layer: ONE app, TWO paths, auto or manual.
///
/// - WiFi: iPhone + laptop on the same LAN. Host = laptop LAN IP
///   (typed in, remembered, or found via Bonjour `_remotekey._tcp`).
/// - USB:  iPhone Personal Hotspot over cable. macOS gateway is
///   `172.20.10.1`. This is NOT USB HID — the cable is a network,
///   the Mac server still injects the input (see PROTOCOL.md).
/// - Auto:  try in order, first success wins:
///   last good IP -> USB gateway -> manual WiFi IP -> Bonjour hosts.
///
/// The wire protocol is identical on both paths, so switching transport
/// mid-session is just a reconnect — no other code changes.
final class TransportManager: NSObject, ObservableObject {
    static let port: NWEndpoint.Port = 8899
    static let usbGateway = "172.20.10.1"

    @Published var mode: TransportMode = .auto
    @Published var manualHost: String = ""
    @Published var isConnected = false
    @Published var isConnecting = false
    @Published var status = "Belum tersambung"
    @Published var activeTransport = "-"
    @Published var needsPairing = false

    /// v1.2: Touch Bar — what the Mac is playing right now
    /// (pushed by the server as {"type":"now_playing", ...}).
    @Published var nowPlaying: NowPlaying?

    /// v1.6.0: screenshot layar Mac (server membalas
    /// {"type":"screenshot","data": base64 JPEG}).
    @Published var screenshotData: Data?
    @Published var screenshotUpdatedAt: Date?
    @Published var screenshotError: String?
    /// v1.6.0: isi clipboard Mac (tombol Ambil di layar Remote).
    @Published var macClipboard: String?

    /// v1.1: trackpad sensitivity 0.5x-2.0x (default 1.0x), persisted.
    @Published var sensitivity: Double = {
        let v = UserDefaults.standard.double(forKey: "remotekey.sensitivity")
        return v == 0 ? 1.0 : v
    }() {
        didSet { UserDefaults.standard.set(sensitivity, forKey: "remotekey.sensitivity") }
    }

    private var connection: NWConnection?
    private var receiveBuffer = ""
    /// Plug-and-play: app keeps searching until a server appears
    /// (e.g. user plugs the cable AFTER opening the app).
    private var autoReconnect = true
    private var parallelConnections: [NWConnection] = []
    private var raceWon = false
    private var token: String? {
        get { UserDefaults.standard.string(forKey: "remotekey.token") }
        set { UserDefaults.standard.set(newValue, forKey: "remotekey.token") }
    }
    private var lastIP: String? {
        get { UserDefaults.standard.string(forKey: "remotekey.lastIP") }
        set { UserDefaults.standard.set(newValue, forKey: "remotekey.lastIP") }
    }

    // Bonjour discovery (best effort; server can advertise with:
    //   dns-sd -R RemoteKey _remotekey._tcp local 8899)
    // v1.1: exposed as @Published so ContentView can list the servers
    // found on WiFi as tappable rows.
    private var browser: NetServiceBrowser?
    private var bonjourServices: [NetService] = []
    @Published var bonjourHosts: [String] = []

    override init() {
        manualHost = UserDefaults.standard.string(forKey: "remotekey.manualHost") ?? ""
        super.init()
        startBonjour()
    }

    func saveManualHost() {
        UserDefaults.standard.set(manualHost, forKey: "remotekey.manualHost")
    }

    /// v1.1: connect straight to a discovered (Bonjour) host.
    func connect(to host: String) {
        manualHost = host
        saveManualHost()
        connect()
    }

    /// v1.1: paste clipboard text to the Mac (see RemoteMessage.text).
    func sendText(_ text: String) {
        guard isConnected, !text.isEmpty else { return }
        sendRaw(RemoteMessage.text(text: text).jsonLine)
    }

    /// v1.6.0: minta screenshot layar Mac (tab Layar).
    func requestScreenshot() {
        guard isConnected else { return }
        screenshotError = nil
        sendRaw(RemoteMessage.screenshot.jsonLine)
    }

    /// v1.6.0: minta isi clipboard Mac (tombol Ambil).
    func requestMacClipboard() {
        guard isConnected else { return }
        sendRaw(RemoteMessage.clipboardGet.jsonLine)
    }

    // MARK: - Connect

    func connect() {
        autoReconnect = true
        disconnect(silent: true)
        isConnecting = true
        status = "Mencari server..."
        let candidates = candidateHosts()
        guard !candidates.isEmpty else {
            isConnecting = false
            status = "Isi IP WiFi dulu, atau pilih USB / Otomatis"
            return
        }
        // Plug-and-play: try ALL candidates in parallel (WiFi IP, USB
        // gateway, Bonjour hosts). First one that answers wins — no
        // waiting for a slow path to time out before trying the next.
        if candidates.count > 1 {
            tryParallel(candidates: candidates)
        } else {
            tryNext(candidates: candidates, index: 0)
        }
    }

    private func tryParallel(candidates: [String]) {
        raceWon = false
        parallelConnections = []
        var finished = 0
        for host in candidates {
            let conn = NWConnection(host: NWEndpoint.Host(host), port: Self.port, using: .tcp)
            parallelConnections.append(conn)
            let timeout = DispatchWorkItem { conn.cancel() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: timeout)
            conn.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    timeout.cancel()
                    if !self.raceWon {
                        self.raceWon = true
                        self.connection = conn
                        for other in self.parallelConnections where other !== conn {
                            other.cancel()
                        }
                        self.parallelConnections = []
                        self.onConnected(host: host)
                    } else {
                        conn.cancel()
                    }
                case .failed, .cancelled:
                    timeout.cancel()
                    finished += 1
                    if finished >= candidates.count && !self.raceWon {
                        self.isConnecting = false
                        self.status = "Server belum ketemu, tetap mencari..."
                        self.scheduleReconnect()
                    }
                default:
                    break
                }
            }
            conn.start(queue: .main)
        }
    }

    private func scheduleReconnect() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self, self.autoReconnect,
                  !self.isConnected, !self.isConnecting else { return }
            self.connect()
        }
    }

    func candidateHosts() -> [String] {
        var list: [String] = []
        func add(_ host: String?) {
            guard let host = host?.trimmingCharacters(in: .whitespaces),
                  !host.isEmpty, !list.contains(host) else { return }
            list.append(host)
        }
        switch mode {
        case .usb:
            add(Self.usbGateway)
        case .wifi:
            add(manualHost); add(lastIP); bonjourHosts.forEach { add($0) }
        case .auto:
            add(lastIP); add(Self.usbGateway); add(manualHost)
            bonjourHosts.forEach { add($0) }
        }
        return list
    }

    private func tryNext(candidates: [String], index: Int) {
        guard index < candidates.count else {
            isConnecting = false
            status = "Server belum ketemu, tetap mencari..."
            scheduleReconnect()
            return
        }
        let host = candidates[index]
        status = "Mencoba \(host)..."
        let conn = NWConnection(host: NWEndpoint.Host(host), port: Self.port, using: .tcp)
        connection = conn
        var timedOut = false
        let timeout = DispatchWorkItem { [weak self] in
            timedOut = true
            conn.cancel()
            self?.tryNext(candidates: candidates, index: index + 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: timeout)

        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self, self.connection === conn else { return }
            switch state {
            case .ready:
                if timedOut { return }
                timeout.cancel()
                self.onConnected(host: host)
            case .failed, .cancelled:
                if timedOut { return }
                timeout.cancel()
                self.tryNext(candidates: candidates, index: index + 1)
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    private func onConnected(host: String) {
        isConnecting = false
        isConnected = true
        lastIP = host
        activeTransport = host == Self.usbGateway ? "USB (\(host))" : "WiFi (\(host))"
        status = "Tersambung via \(activeTransport)"
        sendRaw("{\"type\":\"hello\",\"token\":\"\(token ?? "")\"}\n")
        receiveLoop()
    }

    func disconnect(silent: Bool = false, manual: Bool = false) {
        if manual { autoReconnect = false } // user sengaja putus = berhenti mencari
        if isConnected { send(.releaseAll) }
        connection?.cancel()
        connection = nil
        for conn in parallelConnections { conn.cancel() }
        parallelConnections = []
        isConnected = false
        isConnecting = false
        needsPairing = false
        if !silent { status = "Terputus"; activeTransport = "-" }
    }

    // MARK: - Send / receive

    func send(_ message: RemoteMessage) {
        guard isConnected else { return }
        sendRaw(message.jsonLine)
    }

    private func sendRaw(_ line: String) {
        guard let conn = connection, let data = line.data(using: .utf8) else { return }
        conn.send(content: data, completion: .contentProcessed({ _ in }))
    }

    func submitPairingCode(_ code: String) {
        let line = "{\"type\":\"pair\",\"code\":\"\(code)\"}\n"
        sendRaw(line)
    }

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self = self, error == nil, let data = data,
                  let text = String(data: data, encoding: .utf8) else {
                if self?.isConnected == true {
                    self?.disconnect()
                    self?.scheduleReconnect()
                }
                return
            }
            self.receiveBuffer += text
            while let nl = self.receiveBuffer.firstIndex(of: "\n") {
                let line = String(self.receiveBuffer[..<nl])
                self.receiveBuffer.removeSubrange(...nl)
                self.handleServerLine(line)
            }
            if self.isConnected { self.receiveLoop() }
        }
    }

    private func handleServerLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "welcome":
            if let newToken = obj["token"] as? String { token = newToken }
            needsPairing = false
            status = "Tersambung via \(activeTransport)"
        case "need_code":
            needsPairing = true
            status = "Masukkan kode pairing 6 digit dari server"
        case "error":
            status = obj["message"] as? String ?? "Error server"
        case "now_playing":
            // v1.2: Touch Bar update from the server.
            let np = NowPlaying(
                source: obj["source"] as? String ?? "",
                state: obj["state"] as? String ?? "stopped",
                title: obj["title"] as? String ?? "",
                artist: obj["artist"] as? String ?? "",
                album: obj["album"] as? String ?? "",
                lyrics: obj["lyrics"] as? String ?? "",
                subtitle: obj["subtitle"] as? String ?? ""
            )
            DispatchQueue.main.async { [weak self] in
                self?.nowPlaying = np.state == "stopped" ? nil : np
            }
        case "screenshot":
            // v1.6.0: jawaban atas {"type":"screenshot"} — satu baris
            // JSON berisi JPEG base64 (bisa ratusan KB; receiveLoop
            // sudah mengakumulasi baris sepanjang apa pun).
            if let b64 = obj["data"] as? String,
               let data = Data(base64Encoded: b64) {
                DispatchQueue.main.async { [weak self] in
                    self?.screenshotData = data
                    self?.screenshotUpdatedAt = Date()
                    self?.screenshotError = nil
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.screenshotError = obj["error"] as? String ?? "Gagal ambil screenshot"
                }
            }
        case "clipboard":
            // v1.6.0: jawaban atas {"type":"clipboard_get"}.
            if let text = obj["text"] as? String {
                DispatchQueue.main.async { [weak self] in
                    self?.macClipboard = text
                }
            }
        default:
            break
        }
    }

    // MARK: - Bonjour

    private func startBonjour() {
        browser = NetServiceBrowser()
        browser?.delegate = self
        browser?.searchForServices(ofType: "_remotekey._tcp", inDomain: "local.")
    }
}

extension TransportManager: NetServiceBrowserDelegate {
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        // Keep a strong reference until it resolves, then add its host.
        bonjourServices.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
        addBonjourHost(service.hostName)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        bonjourServices.removeAll { $0 === service }
        if let host = service.hostName {
            DispatchQueue.main.async { [weak self] in
                self?.bonjourHosts.removeAll { $0 == host }
            }
        }
    }

    private func addBonjourHost(_ host: String?) {
        guard let host = host, !host.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self, !self.bonjourHosts.contains(host) else { return }
            self.bonjourHosts.append(host)
        }
    }
}

extension TransportManager: NetServiceDelegate {
    func netServiceDidResolveAddress(_ sender: NetService) {
        addBonjourHost(sender.hostName)
    }
}
