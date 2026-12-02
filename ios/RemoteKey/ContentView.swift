import SwiftUI

struct ContentView: View {
    @EnvironmentObject var transport: TransportManager
    @State private var tab: Tab = .trackpad
    @State private var pairingCode = ""

    enum Tab: String, CaseIterable {
        case trackpad = "Trackpad"
        case keyboard = "Keyboard"
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 12) {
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
                    Text("Mode USB = Personal Hotspot via kabel. Nyalakan hotspot di iPhone, colok kabel, server tetap di port 8899.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                }

                HStack {
                    Text(transport.status)
                        .font(.caption)
                        .foregroundColor(transport.isConnected ? .green : .secondary)
                    Spacer()
                    Text(transport.activeTransport)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)

                HStack(spacing: 12) {
                    Button(transport.isConnected ? "Putus" : "Sambung") {
                        if transport.isConnected { transport.disconnect(manual: true) }
                        else { transport.connect() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(transport.isConnecting)
                    if transport.isConnecting { ProgressView() }
                }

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

                Picker("Mode", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { t in
                        Text(t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if tab == .trackpad {
                    TrackpadView { msg in transport.send(msg) }
                        .frame(maxWidth: .infinity, maxHeight: 320)
                        .padding(.horizontal)
                    Text("1 jari geser = gerak • tap = klik kiri • tap 2 jari = klik kanan • double tap = double klik • geser 2 jari = scroll")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Spacer()
                } else {
                    ScrollView {
                        KeyboardView { msg in transport.send(msg) }
                            .padding(.horizontal)
                    }
                }
            }
            .navigationTitle("RemoteKey")
            .navigationBarTitleDisplayMode(.inline)
            // Plug-and-play: buka app = langsung cari & sambung sendiri,
            // tidak perlu tap Sambung. Kalau server belum jalan / kabel
            // belum dicolok, app tetap mencari tiap 3 detik sampai ketemu.
            .onAppear { transport.connect() }
        }
    }
}
