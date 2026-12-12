import Foundation
import Network
import Combine
import UIKit
import AVFoundation
import BackgroundTasks
import CryptoKit
import UniformTypeIdentifiers

/// Transport layer: ONE app, TWO paths, auto or manual.
///
/// - WiFi: iPhone + laptop on the same LAN. Host = laptop LAN IP
///   (typed in, remembered, or found via Bonjour `_remotekey._tcp`).
/// - USB:  iPhone Personal Hotspot over cable. This is NOT USB HID —
///   the cable is a network, the Mac server still injects the input
///   (see PROTOCOL.md). v1.6.4: on the hotspot network the iPhone
///   itself is `172.20.10.1` — the Mac gets `172.20.10.2` (or .3/.4),
///   so the app scans the tether subnet + Bonjour hosts; connecting
///   to .1 meant connecting to the phone itself, which is why USB
///   mode never found the server before this fix.
/// - Auto:  try in order, first success wins:
///   last good IP -> USB tether subnet -> manual WiFi IP -> Bonjour hosts.
///
/// The wire protocol is identical on both paths, so switching transport
/// mid-session is just a reconnect — no other code changes.
/// v1.6.6: the server's own health report ({"type":"debug_status"}).
struct ServerDebugInfo {
    var accessibility: Bool? // nil = unknown (old server / not macOS)
    var quartz: Bool
    var uptimeSec: Int
    var messages: Int
    var keys: Int
    var texts: Int
    var clicks: Int
    var mouse: Int
    var clients: Int
    var lastMessage: String
    var pid: Int
}

final class TransportManager: NSObject, ObservableObject {
    static let port: NWEndpoint.Port = 8899
    /// v1.6.4: the Mac's address on the iPhone hotspot network.
    /// The iPhone itself is 172.20.10.1; the Mac usually gets .2,
    /// sometimes .3/.4 depending on the DHCP lease.
    static let usbScanHosts = ["172.20.10.2", "172.20.10.3", "172.20.10.4"]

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
    /// v1.10.0: manual file/photo clipboard — progress + result line
    /// shown under the Kirim File / Ambil File buttons, and whether
    /// a transfer is running (buttons disabled meanwhile).
    @Published var fileStatus = ""
    @Published var fileBusy = false

    /// v1.6.17: apakah Mac sedang di kolom teks yang bisa diedit
    /// (dicek server tiap 2 detik via Accessibility API).
    /// nil = belum/tidak bisa ditentukan — app menganggap boleh
    /// (fail-open) supaya deteksi yang gagal tidak mematikan ketik.
    @Published var macTextFocus: Bool?
    /// App Mac yang sedang di depan + role elemen fokusnya
    /// (misal "Notes" / "AXTextArea"), untuk label di pill.
    @Published var macFrontApp = ""
    @Published var macFocusRole = ""

    /// v1.6.17: bolehkah teks diketik ke Mac sekarang? Hanya false
    /// yang memblokir — unknown (nil) tetap boleh.
    var canTypeIntoMac: Bool { macTextFocus != false }

    /// v1.6.6: Debug tab — counters + log + server status, so a
    /// "connected but typing does nothing" report can be pinned to
    /// either the network (no acks) or the Mac's Accessibility
    /// permission (server says injection is blocked).
    @Published var debugLog: [String] = []
    @Published var messagesSent = 0
    @Published var acksReceived = 0
    @Published var lastAck = "-"
    @Published var lastPingMs: Double?
    @Published var serverDebug: ServerDebugInfo?
    @Published var debugStatusNote = ""
    @Published var usbScanResult = ""
    private var pingSentAt: Date?

    /// v1.1: trackpad sensitivity 0.5x-2.0x (default 1.0x), persisted.
    @Published var sensitivity: Double = {
        let v = UserDefaults.standard.double(forKey: "remotekey.sensitivity")
        return v == 0 ? 1.0 : v
    }() {
        didSet { UserDefaults.standard.set(sensitivity, forKey: "remotekey.sensitivity") }
    }

    private var connection: NWConnection?
    /// v1.6.4: raw bytes, not a String. Splitting on newline BYTES
    /// keeps multi-byte UTF-8 characters intact even when one is
    /// split across two TCP chunks (decoding per chunk could fail
    /// and drop the whole connection).
    private var receiveData = Data()
    /// Plug-and-play: app keeps searching until a server appears
    /// (e.g. user plugs the cable AFTER opening the app).
    private var autoReconnect = true
    private var parallelConnections: [NWConnection] = []
    private var raceWon = false
    private var token: String? {
        get { UserDefaults.standard.string(forKey: "remotekey.token") }
        set {
            UserDefaults.standard.set(newValue, forKey: "remotekey.token")
            // v1.6.18: keep the keyboard extension's copy in sync.
            saveToAppGroup()
        }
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

    /// v1.6.15: block-based NotificationCenter observers die with
    /// their token — keep them alive for the app's lifetime.
    private var clipboardObservers: [NSObjectProtocol] = []

    override init() {
        manualHost = UserDefaults.standard.string(forKey: "remotekey.manualHost") ?? ""
        super.init()
        startBonjour()
        // v1.6.15: watch the iPhone pasteboard for auto-sync to the
        // Mac — a change notice (copy anywhere while the app runs)
        // and becoming active (returning after copying elsewhere).
        // iOS gives no background clipboard observation, so the app
        // must be open (or opened after copying); see SetupView.
        // Block-based observers die with their token, so keep them.
        let changed = NotificationCenter.default.addObserver(
            forName: UIPasteboard.changedNotification, object: nil,
            queue: .main) { [weak self] _ in self?.checkIPhoneClipboard() }
        let active = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil,
            queue: .main) { [weak self] _ in self?.checkIPhoneClipboard() }
        clipboardObservers = [changed, active]
        // v1.6.16: background operation — register the periodic
        // refresh task (must happen at launch) and re-arm the audio
        // keep-alive if the user left it on.
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: Self.refreshTaskID, using: nil) { [weak self] task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleAppRefresh(refresh)
        }
        scheduleAppRefresh()
        if backgroundKeepAlive { startBackgroundKeepAlive() }
    }

    func saveManualHost() {
        UserDefaults.standard.set(manualHost, forKey: "remotekey.manualHost")
    }

    /// v1.6.7: one connection factory — TCP_NODELAY so small trackpad
    /// moves are sent immediately instead of waiting for Nagle's
    /// delayed-ACK timer (the cursor lag the user reported).
    private static func makeConnection(host: String) -> NWConnection {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcp)
        return NWConnection(host: NWEndpoint.Host(host), port: Self.port, using: params)
    }

    /// v1.1: connect straight to a discovered (Bonjour) host.
    func connect(to host: String) {
        manualHost = host
        saveManualHost()
        connect()
    }

    /// v1.1: paste clipboard text to the Mac (see RemoteMessage.text).
    /// v1.6.17: returns false (sends nothing) when the Mac is known
    /// NOT to be in a text field — typing into Finder/a button would
    /// spray keystrokes or trigger shortcuts instead. Callers that
    /// show feedback (Tempel) use the return value.
    @discardableResult
    func sendText(_ text: String) -> Bool {
        guard isConnected, !text.isEmpty else { return false }
        guard canTypeIntoMac else { return false }
        sendRaw(RemoteMessage.text(text: text).jsonLine)
        return true
    }

    /// v1.6.0: minta screenshot layar Mac (tab Layar).
    func requestScreenshot() {
        guard isConnected else { return }
        screenshotError = nil
        sendRaw(RemoteMessage.screenshot.jsonLine)
    }

    /// v1.6.8: tap the screenshot = click the Mac at that point,
    /// then refresh the picture so the result is visible.
    func screenTap(x: Double, y: Double, button: String) {
        guard isConnected else { return }
        send(.screenTap(x: x, y: y, button: button))
        refreshScreenshotSoon()
    }

    /// v1.6.8: drag on the screenshot = move the Mac cursor.
    func screenMove(x: Double, y: Double) {
        guard isConnected else { return }
        send(.screenMove(x: x, y: y))
    }

    /// v1.6.13: two-finger drag on the screenshot = scroll the Mac
    /// screen (same `scroll` message the trackpad sends, same
    /// scale: finger delta x2.0). No ack — scroll is too frequent.
    func scroll(dx: Int, dy: Int) {
        guard isConnected else { return }
        send(.scroll(dx: dx, dy: dy))
    }

    /// v1.6.8: refresh the picture after a drag ends.
    func screenDragEnded() {
        refreshScreenshotSoon()
    }

    private func refreshScreenshotSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.requestScreenshot()
        }
    }

    /// v1.6.0: minta isi clipboard Mac (tombol Ambil).
    func requestMacClipboard() {
        guard isConnected else { return }
        sendRaw(RemoteMessage.clipboardGet.jsonLine)
    }

    /// v1.6.14: auto clipboard sync preference (persisted in
    /// UserDefaults; the server forgets it on disconnect, so it is
    /// re-sent on every welcome). Stored as a plain UserDefaults
    /// value — not @AppStorage, which does not publish from a class.
    var clipboardAutoSync: Bool {
        get { UserDefaults.standard.bool(forKey: "clipboardAutoSync") }
        set { UserDefaults.standard.set(newValue, forKey: "clipboardAutoSync") }
    }

    /// v1.6.14: turn Mac -> iPhone auto-sync on/off. Saves the
    /// preference (so it survives app restarts) and tells the
    /// server right away when connected; otherwise it applies on
    /// the next connect (see the welcome handler).
    func setClipboardSync(_ enabled: Bool) {
        clipboardAutoSync = enabled
        if isConnected { send(.clipboardSync(enabled: enabled)) }
    }

    /// v1.6.15: auto clipboard sync iPhone -> Mac (the reverse of
    /// v1.6.14). Preference, same UserDefaults pattern as the
    /// Mac -> iPhone toggle.
    var clipboardToMacAutoSync: Bool {
        get { UserDefaults.standard.bool(forKey: "clipboardToMacAutoSync") }
        set { UserDefaults.standard.set(newValue, forKey: "clipboardToMacAutoSync") }
    }

    /// v1.6.15: turn iPhone -> Mac auto-sync on/off. Saves the
    /// preference; when turning on while connected, checks the
    /// current iPhone clipboard right away.
    func setClipboardToMacSync(_ enabled: Bool) {
        clipboardToMacAutoSync = enabled
        if enabled { checkIPhoneClipboard() }
    }

    /// Last clipboard text the app knows about — either pushed to
    /// the Mac or received from it. The echo guard: without it, a
    /// text the Mac just pushed to the iPhone would be pushed
    /// straight back to the Mac, and vice versa.
    private var lastClipboardText: String?

    /// v1.6.15: read the iPhone pasteboard once and, if it changed
    /// and auto-sync to the Mac is on, push it to the server (which
    /// sets the Mac pasteboard — Cmd+V on the Mac pastes it).
    /// Called on pasteboard changes, on becoming active, and when
    /// the toggle is turned on. No polling: iOS shows a "pasted
    /// from ..." banner on every pasteboard read, so reads happen
    /// only on real changes.
    func checkIPhoneClipboard() {
        guard clipboardToMacAutoSync, isConnected else { return }
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        guard text != lastClipboardText else { return }
        lastClipboardText = text
        send(.clipboardSet(text: text))
    }

    // MARK: - v1.10.0 Manual file/photo clipboard
    //
    // The user chose MANUAL for files (auto stays text-only): tap
    // "Kirim File" to push whatever file/photo is on the iPhone
    // pasteboard (copied in Files/Photos/…) to the Mac pasteboard,
    // tap "Ambil File" to pull the Mac pasteboard's files/image
    // onto the iPhone pasteboard. Wire format (both directions):
    // file_begin {id,name,size,uti,sha256,index,count}, then
    // file_chunk {id,data:base64} lines (192 KB raw), then
    // file_end {id}; the receiver answers file_ack / file_error.
    // 100 MB cap per file, SHA-256 verified before the pasteboard
    // is set. Multi-file copies travel sequentially as one batch;
    // the pasteboard is written once the whole batch lands.

    private static let fileMaxBytes = 100 * 1024 * 1024
    private static let fileChunkBytes = 192 * 1024

    private struct OutgoingFile {
        let id: String
        let name: String
        let uti: String
        let url: URL
        let size: Int
        let sha256: String
    }

    private struct IncomingFile {
        let name: String
        let uti: String
        let size: Int
        let sha256: String
        let url: URL
        var received = 0
        var hasher = SHA256()
        var handle: FileHandle?
    }

    private var pendingFileAcks: Set<String> = []
    private var sentFileNames: [String] = []
    private var incomingFiles: [String: IncomingFile] = [:]
    private var incomingBatch: [(name: String, uti: String, url: URL)] = []
    private var incomingExpected = 0
    private var fileWatchdog: DispatchWorkItem?

    private func sendJSON(_ dict: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let line = String(data: data, encoding: .utf8) else { return }
        sendRaw(line + "\n")
    }

    /// Old servers ignore file messages entirely — if nothing comes
    /// back, say so instead of spinning forever.
    private func armFileWatchdog(seconds: TimeInterval = 8) {
        fileWatchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.fileBusy else { return }
            self.fileBusy = false
            self.pendingFileAcks = []
            self.fileStatus = "Tidak ada balasan — server belum mendukung file, update server via one-liner di README"
        }
        fileWatchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func finishFileTransfer(_ message: String) {
        fileWatchdog?.cancel()
        fileBusy = false
        fileStatus = message
    }

    private static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let block = try? handle.read(upToCount: 1024 * 1024),
              !block.isEmpty {
            hasher.update(data: block)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// "Kirim File": read file/photo items off the iPhone
    /// pasteboard and stream them to the Mac.
    func sendPasteboardFilesToMac() {
        guard isConnected, !fileBusy else { return }
        // One candidate per pasteboard item: the most specific
        // registered type that is data/image/movie/audio — never
        // plain text or a bare URL (those are the text sync's job).
        var candidates: [(provider: NSItemProvider, typeID: String)] = []
        for provider in UIPasteboard.general.itemProviders {
            let chosen = provider.registeredTypeIdentifiers.first { id in
                guard let ut = UTType(id) else { return false }
                if ut.conforms(to: .plainText) || ut.conforms(to: .url) {
                    return false
                }
                return ut.conforms(to: .data) || ut.conforms(to: .image)
                    || ut.conforms(to: .movie) || ut.conforms(to: .audio)
            }
            if let chosen = chosen {
                candidates.append((provider, chosen))
            }
        }
        guard !candidates.isEmpty else {
            fileStatus = "Clipboard iPhone tidak ada file/foto — copy dulu di Files atau Photos"
            return
        }
        fileBusy = true
        fileStatus = "Menyiapkan file…"
        armFileWatchdog(seconds: 20)
        // Materialize every item to a temp file first (the load
        // completion's URL dies when the handler returns), then
        // send the batch sequentially.
        var prepared: [OutgoingFile] = []
        var skipped: [String] = []
        func prepareNext(_ index: Int) {
            guard index < candidates.count else {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    if prepared.isEmpty {
                        self.finishFileTransfer(skipped.first
                            ?? "Clipboard iPhone tidak ada file/foto")
                        return
                    }
                    self.sentFileNames = prepared.map { $0.name }
                    self.pendingFileAcks = Set(prepared.map { $0.id })
                    self.sendOutgoing(prepared, at: 0)
                }
                return
            }
            let (provider, typeID) = candidates[index]
            provider.loadFileRepresentation(forTypeIdentifier: typeID) { url, _ in
                defer { prepareNext(index + 1) }
                guard let url = url,
                      let size = ((try? FileManager.default
                        .attributesOfItem(atPath: url.path))?[.size]
                        as? NSNumber)?.intValue
                else { return }
                // Filename: the provider's suggested name, with an
                // extension from the type when it has none.
                var name = provider.suggestedName ?? "file"
                if (name as NSString).pathExtension.isEmpty,
                   let ext = UTType(typeID)?.preferredFilenameExtension {
                    name += "." + ext
                }
                guard size <= Self.fileMaxBytes else {
                    skipped.append("\(name) terlalu besar (\(size / (1024 * 1024)) MB, maks 100 MB)")
                    return
                }
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("rk-out-\(UUID().uuidString)-\(name)")
                guard (try? FileManager.default.copyItem(at: url, to: tmp)) != nil,
                      let hash = Self.sha256Hex(ofFileAt: tmp) else { return }
                prepared.append(OutgoingFile(
                    id: UUID().uuidString, name: name, uti: typeID,
                    url: tmp, size: size, sha256: hash))
            }
        }
        prepareNext(0)
    }

    private func sendOutgoing(_ files: [OutgoingFile], at index: Int) {
        guard index < files.count else {
            armFileWatchdog()  // now waiting for the acks
            return
        }
        let file = files[index]
        fileStatus = "Mengirim \(file.name)…"
        sendJSON(["type": "file_begin", "id": file.id, "name": file.name,
                  "size": file.size, "uti": file.uti,
                  "sha256": file.sha256,
                  "index": index, "count": files.count])
        guard let handle = try? FileHandle(forReadingFrom: file.url) else {
            sendJSON(["type": "file_end", "id": file.id])
            sendOutgoing(files, at: index + 1)
            return
        }
        var sent = 0
        func sendNextChunk() {
            guard let block = try? handle.read(upToCount: Self.fileChunkBytes),
                  !block.isEmpty else {
                try? handle.close()
                try? FileManager.default.removeItem(at: file.url)
                sendJSON(["type": "file_end", "id": file.id])
                sendOutgoing(files, at: index + 1)
                return
            }
            sent += block.count
            if file.size > 0 {
                fileStatus = "Mengirim \(file.name) \(sent * 100 / file.size)%"
            }
            // Paced: wait for the socket to take each chunk before
            // queueing the next, so a 100 MB file never buffers
            // whole in memory.
            sendRawPaced(JSONSerialization.line(
                ["type": "file_chunk", "id": file.id,
                 "data": block.base64EncodedString()])) {
                DispatchQueue.main.async { sendNextChunk() }
            }
        }
        sendNextChunk()
    }

    /// "Ambil File": ask the server for the Mac pasteboard's
    /// files/image; they arrive as file_begin/chunk/end.
    func requestMacFiles() {
        guard isConnected, !fileBusy else { return }
        fileBusy = true
        fileStatus = "Meminta file dari Mac…"
        incomingBatch = []
        incomingExpected = 0
        armFileWatchdog()
        sendJSON(["type": "file_get"])
    }

    private func handleFileBegin(_ obj: [String: Any]) {
        guard let id = obj["id"] as? String,
              let name = obj["name"] as? String,
              let size = obj["size"] as? Int else { return }
        armFileWatchdog(seconds: 20)
        fileBusy = true
        let uti = obj["uti"] as? String ?? "public.data"
        let count = obj["count"] as? Int ?? 1
        if (obj["index"] as? Int ?? 0) == 0 {
            incomingBatch = []
            incomingExpected = count
        }
        // Received files live in Application Support (not tmp): the
        // pasteboard provider reads the file lazily when the user
        // pastes, possibly long after the transfer.
        let dir = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RemoteKeyInbox", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        pruneFileInbox(dir)
        var dest = dir.appendingPathComponent(
            (name as NSString).lastPathComponent)
        var n = 1
        while FileManager.default.fileExists(atPath: dest.path) {
            let stem = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            dest = dir.appendingPathComponent(
                ext.isEmpty ? "\(stem)-\(n)" : "\(stem)-\(n).\(ext)")
            n += 1
        }
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        var entry = IncomingFile(
            name: name, uti: uti, size: size,
            sha256: obj["sha256"] as? String ?? "", url: dest)
        entry.handle = try? FileHandle(forWritingTo: dest)
        incomingFiles[id] = entry
        fileStatus = "Menerima \(name)…"
    }

    private func handleFileChunk(_ obj: [String: Any]) {
        guard let id = obj["id"] as? String,
              var entry = incomingFiles[id],
              let b64 = obj["data"] as? String,
              let raw = Data(base64Encoded: b64) else { return }
        entry.handle?.write(raw)
        entry.hasher.update(data: raw)
        entry.received += raw.count
        incomingFiles[id] = entry
        armFileWatchdog(seconds: 20)
        if entry.size > 0 {
            fileStatus = "Menerima \(entry.name) \(entry.received * 100 / entry.size)%"
        }
    }

    private func handleFileEnd(_ obj: [String: Any]) {
        guard let id = obj["id"] as? String,
              var entry = incomingFiles.removeValue(forKey: id)
        else { return }
        try? entry.handle?.close()
        entry.handle = nil
        let hash = entry.hasher.finalize()
            .map { String(format: "%02x", $0) }.joined()
        guard entry.received == entry.size, hash == entry.sha256 else {
            try? FileManager.default.removeItem(at: entry.url)
            sendJSON(["type": "file_error", "id": id,
                      "message": "\(entry.name) rusak di jalan"])
            finishFileTransfer("\(entry.name) rusak di jalan (hash tidak cocok) — coba lagi")
            return
        }
        incomingBatch.append((entry.name, entry.uti, entry.url))
        sendJSON(["type": "file_ack", "id": id, "name": entry.name])
        guard incomingBatch.count >= incomingExpected else { return }
        // Whole batch landed: write the pasteboard once, one
        // provider per file, so multi-file paste works in Files.
        let providers = incomingBatch.map { file -> NSItemProvider in
            let provider = NSItemProvider()
            provider.suggestedName = file.name
            let url = file.url
            provider.registerFileRepresentation(
                forTypeIdentifier: file.uti,
                fileOptions: [], visibility: .all) { completion in
                completion(url, false, nil)
                return Progress(totalUnitCount: 1)
            }
            return provider
        }
        UIPasteboard.general.itemProviders = providers
        let names = incomingBatch.map { $0.name }.joined(separator: ", ")
        incomingBatch = []
        incomingExpected = 0
        finishFileTransfer("Diterima dari Mac: \(names) — tekan lama → Tempel")
    }

    private func handleFileAck(_ obj: [String: Any]) {
        guard let id = obj["id"] as? String else { return }
        pendingFileAcks.remove(id)
        armFileWatchdog()
        if pendingFileAcks.isEmpty, fileBusy {
            finishFileTransfer(
                "Terkirim ke Mac: \(sentFileNames.joined(separator: ", ")) — ⌘V di Mac")
        }
    }

    private func handleFileError(_ obj: [String: Any]) {
        let message = obj["message"] as? String ?? "Transfer file gagal"
        if let id = obj["id"] as? String {
            pendingFileAcks.remove(id)
            if !pendingFileAcks.isEmpty {
                fileStatus = message
                armFileWatchdog()
                return
            }
        }
        finishFileTransfer(message)
    }

    /// Keep the inbox from growing forever: drop files older than
    /// a week whenever a new one arrives.
    private func pruneFileInbox(_ dir: URL) {
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey]))
            ?? []
        for item in items {
            let modified = (try? item.resourceValues(
                forKeys: [.contentModificationDateKey]))?
                .contentModificationDate
            if let modified = modified, modified < cutoff {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }

    // MARK: - v1.6.16 Background operation

    /// Identifier for the periodic background refresh. Must also be
    /// listed in Info.plist (BGTaskSchedulerPermittedIdentifiers)
    /// or the system never launches the task.
    static let refreshTaskID = "com.bangmujer.remotekey.refresh"

    /// v1.6.18: share the pairing token + current host with the
    /// keyboard extension via the App Group (group.com.bangmujer.
    /// remotekey). The extension runs in its own process and reads
    /// these to connect to the Mac by itself. Called on every
    /// connect (host) and every token save.
    private func saveToAppGroup(host: String? = nil) {
        guard let group = UserDefaults(suiteName: "group.com.bangmujer.remotekey") else { return }
        if let token = token { group.set(token, forKey: "remotekey.token") }
        if let host = host { group.set(host, forKey: "remotekey.lastHost") }
    }

    /// v1.6.16: keep the app alive in the background with silent
    /// audio. iOS suspends ordinary apps minutes after they leave
    /// the foreground — with an audio session playing, the app
    /// stays alive, so the socket stays connected and the
    /// pasteboard observers keep firing. Apple rejects silent-audio
    /// keep-alive in App Store review; this app is sideloaded for
    /// personal use only, so that rule does not apply here. Costs
    /// battery (the app never sleeps); the toggle is the off
    /// switch, and iOS can still kill the app under memory pressure
    /// (the refresh task below re-arms it).
    var backgroundKeepAlive: Bool {
        get { UserDefaults.standard.bool(forKey: "backgroundKeepAlive") }
        set { UserDefaults.standard.set(newValue, forKey: "backgroundKeepAlive") }
    }

    private var keepAlivePlayer: AVAudioPlayer?
    private var audioInterruptionObserver: NSObjectProtocol?

    func setBackgroundKeepAlive(_ enabled: Bool) {
        backgroundKeepAlive = enabled
        if enabled { startBackgroundKeepAlive() } else { stopBackgroundKeepAlive() }
    }

    /// Start the silent-audio keep-alive: a 1-second silent WAV
    /// (silence.wav, zero-filled) looped forever at volume 0.
    /// Also re-arms after an interruption (e.g. a phone call) ends.
    func startBackgroundKeepAlive() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        if keepAlivePlayer == nil {
            guard let url = Bundle.main.url(forResource: "silence", withExtension: "wav") else {
                log("Keep-alive: silence.wav tidak ada di bundle")
                return
            }
            keepAlivePlayer = try? AVAudioPlayer(contentsOf: url)
            keepAlivePlayer?.numberOfLoops = -1
            keepAlivePlayer?.volume = 0
            keepAlivePlayer?.prepareToPlay()
            if audioInterruptionObserver == nil {
                audioInterruptionObserver = NotificationCenter.default.addObserver(
                    forName: AVAudioSession.interruptionNotification, object: session,
                    queue: .main) { [weak self] note in
                    guard let self = self, self.backgroundKeepAlive else { return }
                    let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if type == AVAudioSession.InterruptionType.ended.rawValue {
                        try? session.setActive(true)
                        self.keepAlivePlayer?.play()
                    }
                }
            }
        }
        keepAlivePlayer?.play()
    }

    func stopBackgroundKeepAlive() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }

    /// Ask iOS to wake the app again in ~15 minutes (the system
    /// decides the exact time; it can be much later when the phone
    /// is idle). The refresh is a safety net, not the instant path:
    /// it re-arms the keep-alive if iOS killed the app and syncs
    /// any clipboard change that happened while the app was dead.
    private func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func handleAppRefresh(_ task: BGAppRefreshTask) {
        // Re-schedule first so the safety net never lapses.
        scheduleAppRefresh()
        var finished = false
        let finish: (Bool) -> Void = { ok in
            guard !finished else { return }
            finished = true
            task.setTaskCompleted(success: ok)
        }
        task.expirationHandler = { finish(false) }
        // Self-heal: if the keep-alive died (iOS killed the app),
        // restart it.
        if backgroundKeepAlive { startBackgroundKeepAlive() }
        // Reconnect if the socket died, then sync any missed copy.
        if !isConnected { connect() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.checkIPhoneClipboard()
            finish(true)
        }
    }

    // MARK: - Connect

    func connect() {
        autoReconnect = true
        disconnect(silent: true)
        restartBonjour()
        isConnecting = true
        status = "Mencari server..."
        let candidates = candidateHosts()
        guard !candidates.isEmpty else {
            isConnecting = false
            status = "Isi IP WiFi dulu, atau pilih USB / Otomatis"
            return
        }
        // Plug-and-play: try ALL candidates in parallel (WiFi IP, USB
        // tether subnet, Bonjour hosts). First one that answers wins — no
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
            let conn = Self.makeConnection(host: host)
            parallelConnections.append(conn)
            let timeout = DispatchWorkItem { conn.cancel() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: timeout)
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
            // v1.6.4: 172.20.10.1 is the iPhone itself — the Mac is
            // .2/.3/.4 on the tether subnet. Scan those, plus Bonjour
            // hosts (the server advertises on the USB interface too).
            Self.usbScanHosts.forEach { add($0) }
            bonjourHosts.forEach { add($0) }
        case .wifi:
            add(manualHost); add(lastIP); bonjourHosts.forEach { add($0) }
        case .auto:
            add(lastIP)
            Self.usbScanHosts.forEach { add($0) }
            add(manualHost)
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
        let conn = Self.makeConnection(host: host)
        connection = conn
        var timedOut = false
        let timeout = DispatchWorkItem { [weak self] in
            timedOut = true
            conn.cancel()
            self?.tryNext(candidates: candidates, index: index + 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: timeout)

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
        // v1.6.4: USB = anything on the tether subnet, or the mode
        // the user picked (a Bonjour .local name can resolve over USB).
        let isUSB = host.hasPrefix("172.20.10.") || mode == .usb
        activeTransport = isUSB ? "USB (\(host))" : "WiFi (\(host))"
        status = "Tersambung via \(activeTransport)"
        sendRaw("{\"type\":\"hello\",\"token\":\"\(token ?? "")\"}\n")
        receiveLoop()
        schedulePing()
        scheduleTextFocusPoll()
        // v1.6.18: share host + token with the keyboard extension.
        saveToAppGroup(host: host)
    }

    /// v1.6.4: heartbeat — keeps the TCP socket alive through APs and
    /// routers that drop idle connections, and surfaces a dead socket
    /// quickly instead of leaving a stale "connected" pill. The server
    /// answers every ping with {"type":"pong"}. Self-terminating:
    /// the chain stops as soon as the app is no longer connected.
    private func schedulePing() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self = self, self.isConnected else { return }
            // v1.8.3: stay silent while waiting for the pairing code —
            // the server closes unauthenticated connections on any
            // non-hello/non-pair message, so a ping here would drop
            // the socket before the user finishes typing the code.
            // The chain keeps running and resumes once paired.
            if !self.needsPairing {
                self.pingSentAt = Date()
                self.send(.ping)
            }
            self.schedulePing()
        }
    }

    /// v1.6.17: poll whether the Mac is in an editable text field —
    /// same self-terminating chain pattern as schedulePing, every
    /// 2s while connected. The server answers
    /// {"type":"text_focus","focused":...,"app":...,"role":...}.
    private func scheduleTextFocusPoll() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self = self, self.isConnected else { return }
            // v1.8.3: same silence rule as schedulePing — a text_focus
            // sent before pairing drops the socket (server closes it),
            // which is why the pairing screen kept vanishing every
            // ~2s while the user typed the code. The chain keeps
            // running and resumes once paired.
            if !self.needsPairing {
                self.send(.textFocus)
            }
            self.scheduleTextFocusPoll()
        }
    }

    func disconnect(silent: Bool = false, manual: Bool = false) {
        if manual { autoReconnect = false } // user sengaja putus = berhenti mencari
        if isConnected { send(.releaseAll) }
        // v1.10.0: a dropped socket kills any file transfer with it.
        fileWatchdog?.cancel()
        if fileBusy {
            fileBusy = false
            fileStatus = "Transfer file terputus — koneksi ke Mac hilang"
        }
        pendingFileAcks = []
        for entry in incomingFiles.values {
            try? entry.handle?.close()
        }
        incomingFiles = [:]
        incomingBatch = []
        incomingExpected = 0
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
        messagesSent += 1
        // v1.6.6: log every send except the mouse/scroll firehose —
        // the Debug tab shows exactly what left the phone.
        // v1.10.0: file chunks are a firehose too.
        if !line.contains("\"mouse_move\"") && !line.contains("\"scroll\"")
            && !line.contains("\"file_chunk\"") {
            log("→ " + String(line.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)))
        }
        conn.send(content: data, completion: .contentProcessed({ _ in }))
    }

    /// v1.10.0: paced send for file chunks — the completion fires
    /// when the socket has taken the bytes, so the next chunk is
    /// only queued then (bounded memory on huge files).
    private func sendRawPaced(_ line: String,
                              completion: @escaping () -> Void) {
        guard let conn = connection, let data = line.data(using: .utf8)
        else { completion(); return }
        messagesSent += 1
        conn.send(content: data, completion: .contentProcessed { _ in
            completion()
        })
    }

    // MARK: - v1.6.6 Debug

    /// Timestamped debug line, newest last, capped at 80.
    func log(_ text: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        debugLog.append("\(f.string(from: Date())) \(text)")
        if debugLog.count > 80 { debugLog.removeFirst(debugLog.count - 80) }
    }

    func clearDebugLog() { debugLog = [] }

    /// Minta status server (izin Accessibility + penghitung pesan).
    /// Server lama (sebelum v1.6.6) tidak menjawab — itu sendiri
    /// jawabannya: update server dulu lewat one-liner di README.
    func requestDebugStatus() {
        guard isConnected else { return }
        serverDebug = nil
        debugStatusNote = "Menunggu balasan server..."
        log("→ minta status server")
        send(.debug(cmd: "status"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self, self.serverDebug == nil else { return }
            self.debugStatusNote = "Server tidak menjawab — kemungkinan server di Mac masih versi lama. Jalankan ulang one-liner install di README."
        }
    }

    /// Tes ketik ujung-ke-ujung: mengetik "tes" lewat jalur text
    /// (sama seperti tab Ketik). Klik dulu kolom teks di Mac.
    func testTypeText() {
        guard isConnected else { return }
        log("→ tes ketik \"tes\"")
        sendText("tes")
    }

    /// Cek jalur USB: coba buka TCP ke 172.20.10.2/.3/.4 port 8899
    /// dan laporkan mana yang menjawab. Kalau semuanya "tidak ada
    /// rute", Personal Hotspot di iPhone belum nyala (atau kabelnya
    /// cuma buat ngecas).
    func scanUSB() {
        usbScanResult = "Memeriksa 172.20.10.2/.3/.4 ..."
        log("USB scan: mulai")
        var remaining = Self.usbScanHosts.count
        for host in Self.usbScanHosts {
            let conn = Self.makeConnection(host: host)
            var done = false
            let timeout = DispatchWorkItem { [weak self] in
                guard let self = self, !done else { return }
                done = true
                conn.cancel()
                self.log("USB \(host): tidak menjawab (timeout 2 dtk)")
                remaining -= 1
                if remaining == 0 { self.usbScanResult = "Selesai — lihat log di bawah" }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: timeout)
            conn.stateUpdateHandler = { [weak self] state in
                guard let self = self else { return }
                switch state {
                case .ready:
                    if !done {
                        done = true
                        timeout.cancel()
                        conn.cancel()
                        self.log("USB \(host): port 8899 TERBUKA — server ada di sini")
                        remaining -= 1
                        if remaining == 0 { self.usbScanResult = "Selesai — lihat log di bawah" }
                    }
                case .failed, .cancelled:
                    if !done {
                        done = true
                        timeout.cancel()
                        self.log("USB \(host): koneksi gagal (tidak ada rute / ditolak)")
                        remaining -= 1
                        if remaining == 0 { self.usbScanResult = "Selesai — lihat log di bawah" }
                    }
                default:
                    break
                }
            }
            conn.start(queue: .main)
        }
    }

    func submitPairingCode(_ code: String) {
        let line = "{\"type\":\"pair\",\"code\":\"\(code)\"}\n"
        sendRaw(line)
    }

    private func receiveLoop() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self = self, error == nil, let data = data else {
                if self?.isConnected == true {
                    self?.disconnect()
                    self?.scheduleReconnect()
                }
                return
            }
            self.receiveData.append(data)
            while let nl = self.receiveData.firstIndex(of: 0x0A) {
                let lineData = self.receiveData[..<nl]
                self.receiveData.removeSubrange(...nl)
                if let line = String(data: lineData, encoding: .utf8) {
                    self.handleServerLine(line)
                }
            }
            if self.isConnected { self.receiveLoop() }
        }
    }

    private func handleServerLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        // v1.6.6: log every reply except the chatty ones (pong every
        // 15s, now_playing every 4s) — screenshot lines are truncated.
        // v1.10.0: file chunks are chatty too.
        if type != "pong" && type != "now_playing" && type != "file_chunk" {
            log("← " + String(line.prefix(120)))
        }
        switch type {
        case "welcome":
            if let newToken = obj["token"] as? String { token = newToken }
            needsPairing = false
            status = "Tersambung via \(activeTransport)"
            // v1.6.14: re-apply the saved auto-sync preference — the
            // server forgets it on disconnect. Only sent when ON;
            // the server defaults to off per connection.
            if clipboardAutoSync { send(.clipboardSync(enabled: true)) }
        case "need_code":
            needsPairing = true
            status = "Masukkan kode pairing 6 digit dari server"
        case "error":
            status = obj["message"] as? String ?? "Error server"
        case "pong":
            // v1.6.6: heartbeat reply — measure round-trip time so
            // the Debug tab shows whether the socket is really alive.
            if let sentAt = pingSentAt {
                lastPingMs = Date().timeIntervalSince(sentAt) * 1000
            }
        case "ack":
            // v1.6.6: server confirms it RECEIVED a key/text/click.
            // Acks arriving + nothing typing on the Mac = the Mac is
            // blocking injection (Accessibility). No acks at all =
            // messages never reach the server (network/socket).
            acksReceived += 1
            let what = obj["for"] as? String ?? "?"
            if what == "key", let code = obj["code"] as? Int {
                lastAck = "key code \(code)"
            } else if what == "text", let chars = obj["chars"] as? Int {
                lastAck = "teks (\(chars) karakter)"
            } else {
                lastAck = what
            }
        case "debug_status":
            // v1.6.6: the server's own health report.
            debugStatusNote = ""
            serverDebug = ServerDebugInfo(
                accessibility: obj["accessibility"] as? Bool,
                quartz: obj["quartz"] as? Bool ?? false,
                uptimeSec: obj["uptime"] as? Int ?? 0,
                messages: obj["messages"] as? Int ?? 0,
                keys: obj["keys"] as? Int ?? 0,
                texts: obj["texts"] as? Int ?? 0,
                clicks: obj["clicks"] as? Int ?? 0,
                mouse: obj["mouse"] as? Int ?? 0,
                clients: obj["clients"] as? Int ?? 0,
                lastMessage: obj["last_message"] as? String ?? "-",
                pid: obj["pid"] as? Int ?? 0
            )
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
            // v1.6.15: also the Mac -> iPhone auto-sync push — record
            // it as the known text so the iPhone -> Mac check does
            // not echo it straight back to the Mac.
            if let text = obj["text"] as? String {
                DispatchQueue.main.async { [weak self] in
                    self?.lastClipboardText = text
                    self?.macClipboard = text
                }
            }
        case "text_focus":
            // v1.6.17: jawaban atas {"type":"text_focus"} — server
            // mengecek elemen fokus Mac via Accessibility API.
            // "focused" bisa null (tidak bisa ditentukan) -> nil.
            let focused = obj["focused"] as? Bool
            let app = obj["app"] as? String ?? ""
            let role = obj["role"] as? String ?? ""
            DispatchQueue.main.async { [weak self] in
                self?.macTextFocus = focused
                self?.macFrontApp = app
                self?.macFocusRole = role
            }
        case "file_begin":
            DispatchQueue.main.async { [weak self] in
                self?.handleFileBegin(obj)
            }
        case "file_chunk":
            DispatchQueue.main.async { [weak self] in
                self?.handleFileChunk(obj)
            }
        case "file_end":
            DispatchQueue.main.async { [weak self] in
                self?.handleFileEnd(obj)
            }
        case "file_ack":
            DispatchQueue.main.async { [weak self] in
                self?.handleFileAck(obj)
            }
        case "file_error":
            DispatchQueue.main.async { [weak self] in
                self?.handleFileError(obj)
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

    /// v1.6.7: re-run Bonjour discovery on every connect attempt —
    /// the browser created once in init can go stale, and a failed
    /// resolve used to fail silently (no host ever appeared).
    private func restartBonjour() {
        browser?.stop()
        bonjourServices.removeAll()
        startBonjour()
    }
}

extension JSONSerialization {
    /// v1.10.0: one JSON object as a protocol line (see PROTOCOL.md).
    static func line(_ dict: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let line = String(data: data, encoding: .utf8) else { return "" }
        return line + "\n"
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

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        log("Bonjour gagal cari: \(errorDict)")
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

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        log("Bonjour gagal resolve \(sender.name): \(errorDict)")
    }
}
