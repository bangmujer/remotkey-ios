import SwiftUI
import UIKit

/// v1.6.6: tab Debug — shows, in one place, whether the problem is
/// the network or the Mac's Accessibility permission:
/// - Acks arriving + nothing typing = server got the keystrokes but
///   macOS drops them (Accessibility for THIS python process).
/// - No acks at all = messages never reach the server (dead socket,
///   wrong host, server not running).
/// - "Server tidak menjawab" after asking for status = the Mac still
///   runs the old server (before v1.6.6) — re-run the README one-liner.
struct DebugView: View {
    @EnvironmentObject var transport: TransportManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // MARK: Koneksi + ping + penghitung
            VStack(alignment: .leading, spacing: 6) {
                Text("Koneksi")
                    .font(.subheadline).fontWeight(.semibold)
                debugRow("Status", transport.isConnected ? "Terhubung — \(transport.activeTransport)" : "Belum terhubung")
                debugRow("Ping", pingText)
                debugRow("Pesan terkirim", "\(transport.messagesSent)")
                debugRow("Ack diterima", "\(transport.acksReceived)")
                debugRow("Ack terakhir", transport.lastAck)
            }
            .padding()
            .glassCard(radius: 16)

            // MARK: Status server
            VStack(alignment: .leading, spacing: 6) {
                Text("Server Mac")
                    .font(.subheadline).fontWeight(.semibold)
                if let s = transport.serverDebug {
                    debugRow("Aksesibilitas", s.accessibility == true ? "OK — injeksi diizinkan" : s.accessibility == false ? "BELUM DIBERIKAN — injeksi diblokir macOS" : "Tidak diketahui")
                    // v1.6.17: fokus kolom teks Mac (dicek tiap 2 detik).
                    debugRow("Kolom teks Mac", transport.macTextFocus == true ? "Ya — \(transport.macFrontApp)" : transport.macTextFocus == false ? "Bukan — \(transport.macFrontApp) (\(transport.macFocusRole))" : "Tidak diketahui")
                    debugRow("Uptime server", uptimeText(s.uptimeSec))
                    debugRow("Pesan diterima server", "\(s.messages) (tombol \(s.keys), teks \(s.texts), klik \(s.clicks), mouse \(s.mouse))")
                    debugRow("Klien terhubung", "\(s.clients)")
                    debugRow("Pesan terakhir server", s.lastMessage)
                } else if !transport.debugStatusNote.isEmpty {
                    Text(transport.debugStatusNote)
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    Text("Belum ada status — tap \"Minta Status Server\".")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .padding()
            .glassCard(radius: 16)

            // MARK: Tombol tes
            HStack(spacing: 10) {
                Button("Minta Status Server") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    transport.requestDebugStatus()
                }
                .buttonStyle(.bordered)
                .disabled(!transport.isConnected)
                Button("Tes Ketik \"tes\"") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    transport.testTypeText()
                }
                .buttonStyle(.bordered)
                .disabled(!transport.isConnected)
                Button("Cek USB") {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    transport.scanUSB()
                }
                .buttonStyle(.bordered)
            }
            if !transport.usbScanResult.isEmpty {
                Text(transport.usbScanResult)
                    .font(.caption).foregroundColor(.secondary)
            }
            Text("Tes Ketik: klik dulu kolom teks di Mac (misal Notes), lalu tap tombolnya — harus muncul \"tes\" di Mac. Kalau ack bertambah tapi tidak muncul, izin Accessibility server yang bermasalah.")
                .font(.caption).foregroundColor(.secondary)

            // MARK: Log (no inner ScrollView — the page itself scrolls)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Log")
                        .font(.subheadline).fontWeight(.semibold)
                    Spacer()
                    Button("Bersihkan") { transport.clearDebugLog() }
                        .font(.caption)
                }
                if transport.debugLog.isEmpty {
                    Text("Belum ada pesan — log muncul saat app mengirim / menerima sesuatu.")
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(transport.debugLog.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .glassCard(radius: 16)
        }
    }

    private var pingText: String {
        if let ms = transport.lastPingMs {
            return String(format: "%.0f ms", ms)
        }
        return transport.isConnected ? "menunggu pong..." : "-"
    }

    private func uptimeText(_ sec: Int) -> String {
        if sec < 60 { return "\(sec) dtk" }
        if sec < 3600 { return "\(sec / 60) mnt" }
        return "\(sec / 3600) jam \(sec % 3600 / 60) mnt"
    }

    private func debugRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption).foregroundColor(.secondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.caption)
                .lineLimit(2)
            Spacer()
        }
    }
}
