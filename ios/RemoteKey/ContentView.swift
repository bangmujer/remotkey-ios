import SwiftUI
import UIKit

/// Layar utama — dipisah dua bagian (v1.5.0) supaya layar kendali
/// tidak kepanjangan:
/// - Remote: kendali langsung (trackpad / keyboard / shortcut /
///   simbol / layar / slide / ketik) + pill status koneksi ringkas di atas.
///   Kalau belum terhubung, pill-nya mengarah ke Setup.
/// - Setup: semua pengaturan koneksi ke server Mac (mode transport,
///   IP manual, cara pakai USB, Sambung/Putus, pairing, server
///   ditemukan, sensitivitas) — pindah ke SetupView.
struct ContentView: View {
    @EnvironmentObject var transport: TransportManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var section: Section = .remote
    @State private var tab: Tab = .trackpad
    @State private var pasteNotice = ""
    @State private var showAbout = false

    enum Section: String, CaseIterable {
        case remote = "Remote"
        case setup = "Setup"
    }

    enum Tab: String, CaseIterable {
        case trackpad = "Trackpad"
        case keyboard = "Keyboard"
        case shortcut = "Shortcut"
        case simbol = "Simbol"
        case layar = "Layar"
        case presentasi = "Slide"
        case ketik = "Ketik"
        case debug = "Debug"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 14) {
                    // MARK: Header — app mark + name + tagline
                    HStack(spacing: 12) {
                        Image(systemName: "keyboard")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(width: 44, height: 44)
                            .background(LiquidGlass.accent)
                            .cornerRadius(10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("RemoteKey")
                                .font(.system(size: 22, weight: .bold))
                            Text("Turn your iPhone into a mouse & keyboard for Mac")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            showAbout = true
                        } label: {
                            Image(systemName: "info.circle")
                                .font(.system(size: 22, weight: .regular))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal)

                    // MARK: Remote / Setup — kendali vs koneksi
                    Picker("Bagian", selection: $section) {
                        ForEach(Section.allCases, id: \.self) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if section == .setup {
                        SetupView()
                    } else {
                        // MARK: Pill status koneksi (ringkas) — tap
                        // untuk buka Setup kalau mau ganti koneksi.
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            section = .setup
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(statusDotColor)
                                    .frame(width: 10, height: 10)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(statusTitle)
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                    Text(statusSubtitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text("Setup")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundColor(LiquidGlass.accent)
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(12)
                            .glassCard(radius: 12)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)

                        if !transport.isConnected && !transport.isConnecting {
                            Button("Coba lagi") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                transport.connect()
                            }
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(LiquidGlass.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .buttonStyle(.plain)
                            .padding(.horizontal)
                        }

                        // MARK: Media keys + paste (only when connected)
                        HStack(spacing: 10) {
                            MediaKeyButton(systemName: "speaker.wave.1", label: "Vol -") {
                                mediaKey(name: "volumedown")
                            }
                            MediaKeyButton(systemName: "speaker.wave.3", label: "Vol +") {
                                mediaKey(name: "volumeup")
                            }
                            MediaKeyButton(systemName: "speaker.slash", label: "Mute") {
                                mediaKey(name: "mute")
                            }
                            MediaKeyButton(systemName: "playpause", label: "Play") {
                                mediaKey(name: "play")
                            }
                            MediaKeyButton(systemName: "doc.on.clipboard", label: "Tempel") {
                                pasteClipboard()
                            }
                            .disabled((UIPasteboard.general.string ?? "").isEmpty)
                            // v1.6.0: Ambil — clipboard Mac -> iPhone
                            // (kebalikan Tempel: copy di Mac, tempel di HP).
                            MediaKeyButton(systemName: "arrow.down.doc", label: "Ambil") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                transport.requestMacClipboard()
                            }
                        }
                        .disabled(!transport.isConnected)
                        .padding(.horizontal)
                        .onChange(of: transport.macClipboard) { text in
                            guard let text = text else { return }
                            transport.macClipboard = nil
                            guard !text.isEmpty else {
                                pasteNotice = "Clipboard Mac kosong"
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    pasteNotice = ""
                                }
                                return
                            }
                            UIPasteboard.general.string = text
                            let preview = text.count > 60 ? String(text.prefix(60)) + "…" : text
                            pasteNotice = "Disalin dari Mac: \(preview)"
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                                pasteNotice = ""
                            }
                        }
                        if !pasteNotice.isEmpty {
                            Text(pasteNotice)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        // v1.10.0: manual file/photo clipboard — copy
                        // a file/photo in Files/Photos, tap Kirim File,
                        // then Cmd+V on the Mac; copy a file in Finder,
                        // tap Ambil File, then long-press Paste here.
                        HStack(spacing: 10) {
                            MediaKeyButton(systemName: "arrow.up.doc", label: "Kirim File") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                transport.sendPasteboardFilesToMac()
                            }
                            MediaKeyButton(systemName: "arrow.down.doc.fill", label: "Ambil File") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                transport.requestMacFiles()
                            }
                        }
                        .disabled(!transport.isConnected || transport.fileBusy)
                        .padding(.horizontal)
                        if !transport.fileStatus.isEmpty {
                            Text(transport.fileStatus)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }

                        // v1.6.1: chip geser, BUKAN segmented picker — 6 tab
                        // tidak muat di segmented picker iPhone, labelnya
                        // kepotong ("Trackp…", "Keybo…", "Shortc…").
                        // Chip ala slider kategori emoji: label utuh,
                        // yang aktif bergradasi, geser otomatis ke tab aktif.
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Tab.allCases, id: \.self) { t in
                                        Button {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            tab = t
                                        } label: {
                                            Text(t.rawValue)
                                                .font(.subheadline)
                                                .fontWeight(.semibold)
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 8)
                                                .background(tab == t ? AnyShapeStyle(LiquidGlass.accent) : AnyShapeStyle(Color.secondary.opacity(0.12)))
                                                .foregroundColor(tab == t ? .white : .primary)
                                                .cornerRadius(999)
                                        }
                                        .buttonStyle(.plain)
                                        .id(t)
                                    }
                                }
                                .padding(.horizontal)
                            }
                            .onChange(of: tab) { newTab in
                                withAnimation {
                                    proxy.scrollTo(newTab, anchor: .center)
                                }
                            }
                        }

                        if tab == .trackpad {
                            TrackpadView(sensitivity: transport.sensitivity) { msg in transport.send(msg) }
                                // minHeight, BUKAN maxHeight: maxHeight tidak
                                // mengembangkan view — trackpad selama ini
                                // hanya setinggi kontennya (~65pt) walau
                                // maxHeight 320/400. minHeight memaksa
                                // tinggi yang diminta.
                                .frame(maxWidth: .infinity, minHeight: Adaptive.trackpadHeight(vertical: verticalSizeClass))
                                .padding(.horizontal)
                            // Tombol klik besar v2: kiri = aksi utama (biru),
                            // kanan = sekunder (abu-abu). 52pt, sudut 10.
                            HStack(spacing: 12) {
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    transport.send(.click(button: "left", action: "tap"))
                                } label: {
                                    Text("Klik Kiri")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity, minHeight: 52)
                                        .background(LiquidGlass.accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    transport.send(.click(button: "right", action: "tap"))
                                } label: {
                                    Text("Klik Kanan")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity, minHeight: 52)
                                        .background(LiquidGlass.keyFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                            .disabled(!transport.isConnected)
                            Text("1 jari geser = gerak • tap = klik kiri • tap 2 jari = klik kanan • double tap = double klik • geser 2 jari = scroll • geser 3 jari = Mission Control / ganti desktop • cubit = zoom")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        } else if tab == .keyboard {
                            // Touch Bar ala MacBook Pro: lagu yang sedang
                            // diputar + kontrol media + panel lirik.
                            TouchBarView(
                                nowPlaying: transport.nowPlaying,
                                isConnected: transport.isConnected,
                                onMessage: { msg in transport.send(msg) }
                            )
                            .padding(.horizontal)
                            KeyboardView { msg in transport.send(msg) }
                                .padding(.horizontal)
                                // TIDAK ada padding atas di sini: dulu ada
                                // .padding(.top, 60) untuk ruang popup tombol,
                                // tapi itu meninggalkan celah kosong besar
                                // di antara Touch Bar dan baris F1 (v1.5.1).
                                // Popup kini boleh sedikit menimpa Touch Bar
                                // saat ditekan — seperti popup keyboard iOS.
                        } else if tab == .simbol {
                            SymbolsView(
                                isConnected: transport.isConnected,
                                onText: { text in transport.sendText(text) }
                            )
                            .padding(.horizontal)
                        } else if tab == .layar {
                            // v1.6.0: lihat screenshot layar Mac.
                            ScreenView(transport: transport)
                                .padding(.horizontal)
                        } else if tab == .presentasi {
                            // v1.6.0: mode presentasi (Keynote/PowerPoint).
                            PresentationView(
                                onMessage: { msg in transport.send(msg) },
                                isConnected: transport.isConnected
                            )
                            .padding(.horizontal)
                        } else if tab == .ketik {
                            // v1.6.2: ketik pakai keyboard native iPhone —
                            // menu sendiri (bukan Tempel / keyboard virtual).
                            NativeTypeView(
                                isConnected: transport.isConnected,
                                onText: { text in transport.sendText(text) },
                                onMessage: { msg in transport.send(msg) },
                                macTextFocus: transport.macTextFocus,
                                macFrontApp: transport.macFrontApp
                            )
                            .padding(.horizontal)
                        } else if tab == .debug {
                            // v1.6.6: tab Debug — status server, ack,
                            // ping, log pesan, tes ketik, cek USB.
                            DebugView()
                                .padding(.horizontal)
                        } else {
                            ShortcutMenuView(
                                onMessage: { msg in transport.send(msg) },
                                isConnected: transport.isConnected
                            )
                            .padding(.horizontal)
                        }
                    }
                }
                .padding(.vertical, 8)
                // iPad / layar lebar: konten dibatasi lebarnya dan
                // ditengahkan — tidak melebar penuh seperti di iPhone.
                .frame(maxWidth: Adaptive.contentMaxWidth(horizontal: horizontalSizeClass))
            }
            .navigationBarHidden(true)
            // v1.9.0: TIDAK lagi memaksa .dark — app mengikuti tema
            // HP (terang/gelap) lewat warna sistem di Design.swift.
            .sheet(isPresented: $showAbout) { AboutView() }
            // Plug-and-play: buka app = langsung cari & sambung sendiri,
            // tidak perlu tap Sambung. Kalau server belum jalan / kabel
            // belum dicolok, app tetap mencari tiap 3 detik sampai ketemu.
            .onAppear { transport.connect() }
        }
    }

    // MARK: - Helpers

    /// Status koneksi jujur (v2): dot + judul + subjudul dari state nyata.
    private var statusDotColor: Color {
        if transport.isConnected { return LiquidGlass.success }
        if transport.isConnecting { return LiquidGlass.searching }
        return LiquidGlass.danger
    }

    private var statusTitle: String {
        if transport.isConnected {
            return transport.activeTransport.hasPrefix("USB") ? "Terhubung — USB" : "Terhubung — WiFi"
        }
        if transport.isConnecting { return "Mencari perangkat…" }
        return transport.status == "Terputus" ? "Koneksi putus" : "Belum terhubung"
    }

    private var statusSubtitle: String {
        if transport.isConnected {
            var s = transport.activeTransport
            if let ping = transport.lastPingMs { s += " · \(Int(ping)) ms" }
            return s
        }
        if transport.isConnecting { return "Mencari Mac di WiFi / USB…" }
        return "Buka Setup untuk sambung ke Mac"
    }

    private func mediaKey(name: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        transport.send(.media(name: name))
    }

    private func pasteClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        // v1.6.17: sendText menahan kalau Mac bukan di kolom teks.
        if transport.sendText(text) {
            pasteNotice = "Menempel \(text.count) karakter..."
        } else {
            pasteNotice = "Mac tidak sedang di kolom teks — ketuk kolom teks di Mac dulu."
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            pasteNotice = ""
        }
    }
}

private struct MediaKeyButton: View {
    let systemName: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: systemName)
                    .font(.system(size: 16, weight: .semibold))
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .glassCard(radius: 12)
        }
        .buttonStyle(.plain)
    }
}
