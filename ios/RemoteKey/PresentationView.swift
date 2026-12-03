import SwiftUI
import UIKit

/// Mode Presentasi (v1.6.0): tombol besar untuk mengendalikan slide
/// di Keynote / PowerPoint dari iPhone.
///
/// - Sebelumnya / Berikutnya: panah kiri / kanan.
/// - Layar Hitam (B) / Layar Putih (W): blank screen saat jeda.
/// - Mulai (F5): mulai slideshow (PowerPoint; di Keynote pakai
///   tombol Play di app, atau atur lewat shortcut buatan sendiri).
/// - Akhiri (Esc): keluar dari slideshow.
struct PresentationView: View {
    var onMessage: (RemoteMessage) -> Void
    var isConnected: Bool

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                bigButton(label: "Sebelumnya", systemName: "chevron.left", code: 123)
                bigButton(label: "Berikutnya", systemName: "chevron.right", code: 124)
            }
            HStack(spacing: 12) {
                smallButton(label: "Layar Hitam", hint: "B", code: 11)
                smallButton(label: "Layar Putih", hint: "W", code: 13)
            }
            HStack(spacing: 12) {
                smallButton(label: "Mulai", hint: "F5", code: 96)
                smallButton(label: "Akhiri", hint: "Esc", code: 53)
            }
            Text("Untuk Keynote & PowerPoint. Tombol Mulai (F5) untuk PowerPoint — Keynote pakai tombol Play di app.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .disabled(!isConnected)
    }

    private func sendKey(code: Int) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onMessage(.key(code: code, down: true, mods: []))
        onMessage(.key(code: code, down: false, mods: []))
    }

    private func bigButton(label: String, systemName: String, code: Int) -> some View {
        Button { sendKey(code: code) } label: {
            VStack(spacing: 8) {
                Image(systemName: systemName)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(LiquidGlass.accent)
                Text(label)
                    .font(.system(size: 15, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 120)
            .glassCard(radius: 18)
        }
        .buttonStyle(.plain)
    }

    private func smallButton(label: String, hint: String, code: Int) -> some View {
        Button { sendKey(code: code) } label: {
            VStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 14, weight: .semibold))
                Text(hint)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .glassCard(radius: 14)
        }
        .buttonStyle(.plain)
    }
}
