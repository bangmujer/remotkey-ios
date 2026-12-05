import SwiftUI
import UIKit

/// Tab Layar (v1.6.0, interaktif sejak v1.6.8): lihat screenshot
/// layar Mac di iPhone — dan kendalikan: ketuk gambar untuk klik di
/// titik itu, geser untuk gerakin kursor, ketuk 2 jari untuk klik
/// kanan. Gambar refresh otomatis setelah tiap aksi.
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
                InteractiveScreenshotView(
                    uiImage: uiImage,
                    onTap: { fx, fy, button in transport.screenTap(x: fx, y: fy, button: button) },
                    onMove: { fx, fy in transport.screenMove(x: fx, y: fy) },
                    onDragEnd: { transport.screenDragEnded() }
                )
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

            Text("Ketuk gambar untuk klik, geser untuk gerakin kursor, ketuk 2 jari untuk klik kanan. Foto diam — bukan video live, gambar refresh otomatis setelah tiap aksi.")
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

/// v1.6.8: screenshot yang bisa disentuh — pola yang sama dengan
/// TrackpadView (UIViewRepresentable + gesture recognizer).
/// Koordinat dikirim sebagai fraksi 0...1 dari gambar, jadi tidak
/// peduli berapa ukuran tampilannya di layar iPhone.
private struct InteractiveScreenshotView: UIViewRepresentable {
    var uiImage: UIImage
    var onTap: (Double, Double, String) -> Void
    var onMove: (Double, Double) -> Void
    var onDragEnd: () -> Void

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.isUserInteractionEnabled = true
        view.image = uiImage
        let tap1 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap1(_:)))
        tap1.numberOfTouchesRequired = 1
        view.addGestureRecognizer(tap1)
        let tap2 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap2(_:)))
        tap2.numberOfTouchesRequired = 2
        view.addGestureRecognizer(tap2)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        uiView.image = uiImage
        context.coordinator.view = uiView
        context.coordinator.onTap = onTap
        context.coordinator.onMove = onMove
        context.coordinator.onDragEnd = onDragEnd
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject {
        weak var view: UIImageView?
        var onTap: ((Double, Double, String) -> Void)?
        var onMove: ((Double, Double) -> Void)?
        var onDragEnd: (() -> Void)?

        /// Titik sentuh -> fraksi gambar (0...1). Gambar tampil
        /// aspectFit, jadi ada letterbox di sekelilingnya — sentuhan
        /// di luar gambar diabaikan.
        private func fraction(at point: CGPoint) -> (Double, Double)? {
            guard let view = view, let image = view.image else { return nil }
            let bounds = view.bounds.size
            let img = image.size
            guard img.width > 0, img.height > 0 else { return nil }
            let scale = min(bounds.width / img.width, bounds.height / img.height)
            let dispW = img.width * scale, dispH = img.height * scale
            let ox = (bounds.width - dispW) / 2, oy = (bounds.height - dispH) / 2
            let fx = (point.x - ox) / dispW, fy = (point.y - oy) / dispH
            guard fx >= 0, fx <= 1, fy >= 0, fy <= 1 else { return nil }
            return (Double(fx), Double(fy))
        }

        @objc func tap1(_ g: UITapGestureRecognizer) {
            guard let view = view,
                  let (fx, fy) = fraction(at: g.location(in: view)) else { return }
            onTap?(fx, fy, "left")
        }

        @objc func tap2(_ g: UITapGestureRecognizer) {
            guard let view = view,
                  let (fx, fy) = fraction(at: g.location(in: view)) else { return }
            onTap?(fx, fy, "right")
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view = view else { return }
            switch g.state {
            case .changed:
                if let (fx, fy) = fraction(at: g.location(in: view)) {
                    onMove?(fx, fy)
                }
            case .ended, .cancelled:
                onDragEnd?()
            default:
                break
            }
        }
    }
}
