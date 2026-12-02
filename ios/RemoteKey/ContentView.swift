import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject var transport: TransportManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var tab: Tab = .trackpad
    @State private var pairingCode = ""
    @State private var pasteNotice = ""
    @State private var showAbout = false

    enum Tab: String, CaseIterable {
        case trackpad = "Trackpad"
        case keyboard = "Keyboard"
        case shortcut = "Shortcut"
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
                            .cornerRadius(12)
                            .shadow(color: .blue.opacity(0.35), radius: 8, x: 0, y: 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("RemoteKey")
                                .font(.system(size: 22, weight: .bold))
                            Text("iPhone jadi keyboard & mouse Mac")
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
                            .fill(transport.isConnected ? Color.green : Color(.systemGray3))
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
                        Text("Server ditemukan")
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
                                            .foregroundColor(.blue)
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

                    // MARK: Media keys + paste (only when connected)
                    HStack(spacing: 10) {
                        MediaKeyButton(systemName: "speaker.wave.1", label: "Vol -") {
                            mediaKey(code: 73)
                        }
                        MediaKeyButton(systemName: "speaker.wave.3", label: "Vol +") {
                            mediaKey(code: 72)
                        }
                        MediaKeyButton(systemName: "speaker.slash", label: "Mute") {
                            mediaKey(code: 74)
                        }
                        MediaKeyButton(systemName: "playpause", label: "Play") {
                            mediaKey(code: 100)
                        }
                        Button("Tempel") {
                            pasteClipboard()
                        }
                        .buttonStyle(.bordered)
                        .disabled(!transport.isConnected || (UIPasteboard.general.string ?? "").isEmpty)
                    }
                    .disabled(!transport.isConnected)
                    .padding(.horizontal)
                    if !pasteNotice.isEmpty {
                        Text(pasteNotice)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Picker("Mode", selection: $tab) {
                        ForEach(Tab.allCases, id: \.self) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if tab == .trackpad {
                        TrackpadView(sensitivity: transport.sensitivity) { msg in transport.send(msg) }
                            .frame(maxWidth: .infinity, maxHeight: Adaptive.trackpadHeight())
                            .padding(.horizontal)
                        // Explicit click buttons (the trackpad gestures
                        // still work too: tap = left, 2-finger tap = right).
                        HStack(spacing: 12) {
                            Button("Klik Kiri") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                transport.send(.click(button: "left", action: "tap"))
                            }
                            .buttonStyle(.bordered)
                            Button("Klik Kanan") {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                transport.send(.click(button: "right", action: "tap"))
                            }
                            .buttonStyle(.bordered)
                        }
                        .disabled(!transport.isConnected)
                        Text("1 jari geser = gerak • tap = klik kiri • tap 2 jari = klik kanan • double tap = double klik • geser 2 jari = scroll")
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
                            // Room above the F1 row so the iOS-style key
                            // popup is not clipped by the scroll view.
                            .padding(.top, 60)
                    } else {
                        ShortcutMenuView(
                            onMessage: { msg in transport.send(msg) },
                            isConnected: transport.isConnected
                        )
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical, 8)
                // iPad / layar lebar: konten dibatasi lebarnya dan
                // ditengahkan — tidak melebar penuh seperti di iPhone.
                .frame(maxWidth: Adaptive.contentMaxWidth(horizontal: horizontalSizeClass))
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showAbout) { AboutView() }
            // Plug-and-play: buka app = langsung cari & sambung sendiri,
            // tidak perlu tap Sambung. Kalau server belum jalan / kabel
            // belum dicolok, app tetap mencari tiap 3 detik sampai ketemu.
            .onAppear { transport.connect() }
        }
    }

    // MARK: - Helpers

    private func mediaKey(code: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        transport.send(.key(code: code, down: true, mods: []))
        transport.send(.key(code: code, down: false, mods: []))
    }

    private func pasteClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        transport.sendText(text)
        pasteNotice = "Menempel \(text.count) karakter..."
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
