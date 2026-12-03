import SwiftUI
import UIKit

/// Tab Layar (v1.6.0): lihat screenshot layar Mac di iPhone.
///
/// Foto diam (bukan video live) — ketuk Segarkan untuk foto baru.
/// Server memotret lewat `screencapture` + mengecilkan ke maks
/// 1200px supaya transfernya cepat. Butuh izin Screen Recording
/// untuk Terminal / Python di Mac — macOS memintanya saat
/// screenshot pertama (System Settings > Privacy & Security >
/// Screen Recording).
struct ScreenView: View {
    @ObservedObject var transport: TransportManager

    var body: some View {
        VStack(spacing: 12) {
            if let data = transport.screenshotData,
               let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.4), lineWidth: 1)
                    )
                if let at = transport.screenshotUpdatedAt {
                    Text("Diambil \(at, style: .time)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else if let err = transport.screenshotError {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(.orange)
                    Text("Screenshot gagal")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Kalau layarnya hitam: beri izin Screen Recording untuk Terminal / Python di Mac (System Settings > Privacy & Security > Screen Recording), lalu restart server.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "display")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("Belum ada gambar layar Mac")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
            }

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                transport.requestScreenshot()
            } label: {
                Label("Segarkan Layar", systemImage: "arrow.clockwise")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!transport.isConnected)

            Text("Foto diam dari layar Mac — bukan video live. Ketuk Segarkan setiap kali mau lihat kondisi terbaru.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .onAppear {
            if transport.screenshotData == nil && transport.isConnected {
                transport.requestScreenshot()
            }
        }
    }
}
