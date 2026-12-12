import SwiftUI
import UIKit

/// Setup — semua pengaturan koneksi ke server Mac, dipisah dari layar
/// Remote (v1.5.0) supaya layar kendali tidak kepanjangan: mode
/// transport (Otomatis / WiFi / USB), IP WiFi manual, cara pakai USB,
/// kartu status + Sambung/Putus, kode pairing, server yang ditemukan
/// (Bonjour), dan sensitivitas trackpad.
struct SetupView: View {
    @EnvironmentObject var transport: TransportManager
    @State private var pairingCode = ""
    // v1.6.14: auto clipboard sync — kept here (@AppStorage only
    // publishes from a View), the value itself lives in
    // TransportManager.clipboardAutoSync (same UserDefaults key).
    @AppStorage("clipboardAutoSync") private var clipboardAutoSync = false
    // v1.6.15: same pattern for the reverse direction.
    @AppStorage("clipboardToMacAutoSync") private var clipboardToMacAutoSync = false
    // v1.6.16: background keep-alive — same pattern.
    @AppStorage("backgroundKeepAlive") private var backgroundKeepAlive = false
    // v1.6.22: keyboard suggestion language + snippets — these live
    // in the APP GROUP (not @AppStorage) because the keyboard
    // extension reads them from the shared suite.
    @State private var suggestLanguage = "id"
    @State private var snippets: [String: String] = [:]
    @State private var newSnippetKey = ""
    @State private var newSnippetValue = ""
    // v1.9.3: keyboard KEY height (Normal 42 / Tinggi 46 / Extra
    // 50) — same App Group, read by the extension. The keyboard's
    // total height follows the content.
    @State private var keyboardHeight = 42

    var body: some View {
        VStack(spacing: 14) {
            // MARK: Transport picker — Auto / WiFi / USB in one app
            Picker("Transport", selection: $transport.mode) {
                ForEach(TransportMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if transport.mode == .wifi || transport.mode == .auto {
                HStack {
                    TextField("IP WiFi laptop (cth. 192.168.1.10)", text: $transport.manualHost)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.numbersAndPunctuation)
                    Button("Simpan") { transport.saveManualHost() }
                }
                .padding(.horizontal)
            }
            if transport.mode == .usb {
                DisclosureGroup("Cara pakai mode USB") {
                    Text("Mode USB = Personal Hotspot via kabel. Nyalakan hotspot di iPhone, colok kabel, server tetap di port 8899.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .font(.caption)
                .padding(.horizontal)
            }

            // MARK: Status card
            HStack(spacing: 12) {
                Circle()
                    .fill(transport.isConnected ? LiquidGlass.success : Color(.systemGray3))
                    .frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(transport.status)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Text(transport.isConnected ? transport.activeTransport : "Pilih mode, lalu Sambung")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button(transport.isConnected ? "Putus" : "Sambung") {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if transport.isConnected { transport.disconnect(manual: true) }
                    else { transport.connect() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(transport.isConnecting)
                if transport.isConnecting { ProgressView() }
            }
            .padding()
            .glassCard(radius: 20)
            .padding(.horizontal)

            if transport.needsPairing {
                HStack {
                    TextField("Kode pairing 6 digit", text: $pairingCode)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.numberPad)
                    Button("Pair") {
                        transport.submitPairingCode(pairingCode)
                        pairingCode = ""
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal)
            }

            // MARK: Server ditemukan (Bonjour)
            VStack(alignment: .leading, spacing: 6) {
                // v1.6.6: judulnya ikut keadaan — dulu judulnya selalu
                // "Server ditemukan" sementara isinya masih "Mencari
                // server di WiFi...", jadi kelihatan kontradiktif.
                Text(transport.bonjourHosts.isEmpty ? "Mencari server..." : "Server ditemukan")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                if transport.bonjourHosts.isEmpty {
                    Text("Mencari server di WiFi...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(transport.bonjourHosts, id: \.self) { host in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            transport.connect(to: host)
                        } label: {
                            HStack {
                                Image(systemName: "laptopcomputer")
                                    .foregroundColor(LiquidGlass.accent)
                                Text(host)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal)

            // MARK: Settings — trackpad sensitivity (0.5x-2.0x)
            HStack(spacing: 10) {
                Image(systemName: "cursorarrow.motionlines")
                    .foregroundColor(.secondary)
                Text("Sensitivitas")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Slider(value: $transport.sensitivity, in: 0.5...2.0, step: 0.1)
                Text(String(format: "%.1fx", transport.sensitivity))
                    .font(.caption)
                    .monospacedDigit()
                    .frame(width: 36, alignment: .trailing)
            }
            .padding(.horizontal)

            // MARK: v1.6.14 — auto clipboard sync Mac -> iPhone
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Salin otomatis dari Mac", isOn: $clipboardAutoSync)
                .tint(LiquidGlass.accent)
                    .font(.subheadline)
                    .onChange(of: clipboardAutoSync) { value in
                        transport.setClipboardSync(value)
                    }
                Text("Kalau aktif, tiap kali kamu copy di Mac, teksnya langsung masuk clipboard iPhone — tinggal tekan lama → Tempel di app mana pun, tanpa tap Ambil. Mati = pakai tombol Ambil seperti biasa.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            // MARK: v1.6.15 — auto clipboard sync iPhone -> Mac
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Salin otomatis ke Mac", isOn: $clipboardToMacAutoSync)
                .tint(LiquidGlass.accent)
                    .font(.subheadline)
                    .onChange(of: clipboardToMacAutoSync) { value in
                        transport.setClipboardToMacSync(value)
                    }
                Text("Kalau aktif, tiap kali kamu copy di iPhone, teksnya langsung masuk clipboard Mac — tinggal ⌘V di Mac, tanpa tap Tempel. Syarat iOS: RemoteKey harus terbuka saat kamu copy, atau dibuka sesudahnya — app yang tertutup tidak bisa memantau clipboard.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            // MARK: v1.10.0 — manual file/photo clipboard
            VStack(alignment: .leading, spacing: 4) {
                Text("File & Foto (manual)")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("Copy file/foto di Files atau Photos, buka RemoteKey, tap Kirim File di tab Remote — lalu ⌘V di Mac (di Finder jadi file, di app chat/dokumen jadi gambar). Sebaliknya: copy file di Finder Mac, tap Ambil File, lalu tekan lama → Tempel di iPhone. Maks 100 MB per file. Server Mac harus versi terbaru (jalankan ulang one-liner install sekali).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            // MARK: v1.6.16 — background keep-alive
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Tetap jalan di latar belakang", isOn: $backgroundKeepAlive)
                .tint(LiquidGlass.accent)
                    .font(.subheadline)
                    .onChange(of: backgroundKeepAlive) { value in
                        transport.setBackgroundKeepAlive(value)
                    }
                Text("Kalau aktif, app tetap hidup di latar (audio senyap) — copy di iPhone tetap ke-sync ke Mac walau RemoteKey tidak dibuka, dan koneksi ke server tetap nyambung. Boros baterai; iOS tetap bisa mematikan app kalau memori penuh (app bangun lagi sendiri berkala buat ngecek clipboard).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            // MARK: v1.6.18 — RemoteKey keyboard (ketik dari app mana pun)
            VStack(alignment: .leading, spacing: 4) {
                Text("Keyboard RemoteKey")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("Nyalakan di Settings → General → Keyboard → Keyboards → Add New Keyboard → RemoteKey, lalu aktifkan \"Allow Full Access\" (wajib — tanpa itu iOS memblokir jaringan keyboard). Setelah itu, di app mana pun (Facebook, Threads, Notes, …) tekan tombol globe ⌨️ untuk pindah ke keyboard RemoteKey dan ketik — ketikanmu langsung masuk ke Mac, bukan ke kolom di iPhone. Keyboard biasa tetap lokal: mengetik dengannya di Facebook tidak akan sampai ke Mac.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            // MARK: v1.6.22 — keyboard: bahasa saran kata + snippet
            VStack(alignment: .leading, spacing: 6) {
                Text("Keyboard — Saran & Snippet")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Picker("Bahasa saran kata", selection: $suggestLanguage) {
                    Text("Indonesia").tag("id")
                    Text("English").tag("en")
                }
                .pickerStyle(.segmented)
                .onChange(of: suggestLanguage) { value in
                    appGroup?.set(value, forKey: "remotekey.suggestLanguage")
                }
                Text("Bahasa bar saran kata di keyboard. Berlaku saat keyboard dibuka lagi.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                // v1.9.3: ukuran tombol keyboard — tinggi tombolnya
                // (Normal 42pt = standar iOS, Tinggi 46, Extra 50).
                // Tinggi total keyboard mengikuti isi (jumlah baris),
                // jadi tombol selalu pas dengan jari. Berlaku saat
                // keyboard dibuka lagi.
                Picker("Ukuran tombol", selection: $keyboardHeight) {
                    Text("Normal").tag(42)
                    Text("Tinggi").tag(46)
                    Text("Extra").tag(50)
                }
                .pickerStyle(.segmented)
                .onChange(of: keyboardHeight) { value in
                    appGroup?.set(value, forKey: "remotekey.keyboardHeight")
                }
                Text("Ukuran tombol keyboard — Normal 42pt (seperti keyboard iOS), Tinggi 46, Extra 50. Berlaku saat keyboard dibuka lagi.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("Snippet — ketik singkatan di keyboard, tekan spasi, jadi teks panjang. Contoh bawaan: \"ttd\" → \"Hormat saya, Ruslim\".")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(snippets.keys.sorted(), id: \.self) { key in
                    HStack {
                        Text(key)
                            .font(.caption)
                            .fontWeight(.bold)
                        Text("→")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(snippets[key] ?? "")
                            .font(.caption)
                            .lineLimit(1)
                        Spacer()
                        Button { removeSnippet(key) } label: {
                            Image(systemName: "trash")
                                .foregroundColor(LiquidGlass.danger)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    TextField("singkatan (cth. ttd)", text: $newSnippetKey)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("teks panjang", text: $newSnippetValue)
                        .textFieldStyle(.roundedBorder)
                        .disableAutocorrection(true)
                    Button("Tambah") { addSnippet() }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal)
        }
        .onAppear { loadKeyboardSettings() }
    }

    // MARK: - v1.6.22 helpers (App Group, shared with the keyboard)

    private var appGroup: UserDefaults? {
        UserDefaults(suiteName: "group.com.bangmujer.remotekey")
    }

    private func loadKeyboardSettings() {
        suggestLanguage = appGroup?.string(forKey: "remotekey.suggestLanguage") ?? "id"
        // v1.9.3: key height — only the three picker values are
        // valid. Values stored by v1.9.1 (320/360/400 total heights)
        // migrate to a key height (320→42, 360→46, 400→50).
        if let h = appGroup?.object(forKey: "remotekey.keyboardHeight") as? NSNumber {
            let v = h.intValue
            if [42, 46, 50].contains(v) {
                keyboardHeight = v
            } else if [320, 360, 400].contains(v) {
                keyboardHeight = v <= 320 ? 42 : (v <= 360 ? 46 : 50)
                appGroup?.set(keyboardHeight, forKey: "remotekey.keyboardHeight")
            } else {
                keyboardHeight = 42
            }
        } else {
            keyboardHeight = 42
        }
        if let data = appGroup?.data(forKey: "remotekey.snippets"),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            snippets = decoded
        } else {
            // First run: one example snippet, saved so the keyboard
            // sees it too (it only reads the shared suite).
            snippets = ["ttd": "Hormat saya,\nRuslim"]
            saveSnippets()
        }
    }

    private func saveSnippets() {
        if let data = try? JSONEncoder().encode(snippets) {
            appGroup?.set(data, forKey: "remotekey.snippets")
        }
    }

    private func addSnippet() {
        let key = newSnippetKey.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty, !newSnippetValue.isEmpty else { return }
        snippets[key] = newSnippetValue
        saveSnippets()
        newSnippetKey = ""
        newSnippetValue = ""
    }

    private func removeSnippet(_ key: String) {
        snippets.removeValue(forKey: key)
        saveSnippets()
    }
}
