import SwiftUI
import UIKit

/// Tab Layar (v1.6.0, interaktif sejak v1.6.8, zoom sejak v1.6.9):
/// lihat screenshot layar Mac di iPhone — dan kendalikan: ketuk
/// gambar untuk klik di titik itu, geser untuk gerakin kursor,
/// ketuk 2 jari untuk klik kanan. Gambar refresh otomatis setelah
/// tiap aksi.
///
/// Foto diam (bukan video live) — ketuk Segarkan untuk foto baru.
/// Server memotret lewat `screencapture` + mengecilkan ke maks
/// 1200px supaya transfernya cepat. Butuh izin Screen Recording
/// untuk Terminal / Python di Mac — macOS memintanya saat
/// screenshot pertama (System Settings > Privacy & Security >
/// Screen Recording).
struct ScreenView: View {
    @ObservedObject var transport: TransportManager
    /// v1.6.9: skala zoom gambar (1 = pas lebar layar).
    @State private var zoomScale: CGFloat = 1

    var body: some View {
        VStack(spacing: 12) {
            if let data = transport.screenshotData,
               let uiImage = UIImage(data: data) {
                InteractiveScreenshotView(
                    uiImage: uiImage,
                    zoomScale: $zoomScale,
                    onTap: { fx, fy, button in transport.screenTap(x: fx, y: fy, button: button) },
                    onMove: { fx, fy in transport.screenMove(x: fx, y: fy) },
                    onDragEnd: { transport.screenDragEnded() }
                )
                // v1.6.9: paksa lebar pas layar — UIImageView mentah
                // ukurannya ikut piksel gambar (1200pt) dan meluber
                // keluar layar, itu yang bikin gambar v1.6.8
                // tampil raksasa terpotong.
                .aspectRatio(CGSize(width: uiImage.size.width, height: uiImage.size.height), contentMode: .fit)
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
                // v1.6.9: tombol zoom − / + (selain cubit & ketuk 2×).
                HStack(spacing: 20) {
                    Button {
                        zoomScale = max(1, zoomScale - 0.5)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.headline)
                    }
                    .disabled(zoomScale <= 1)
                    Text("\(Int(zoomScale * 100))%")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .frame(minWidth: 48)
                        .onTapGesture { zoomScale = 1 }
                    Button {
                        zoomScale = min(4, zoomScale + 0.5)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.headline)
                    }
                    .disabled(zoomScale >= 4)
                }
                .buttonStyle(.bordered)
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

            Text("Ketuk gambar untuk klik, geser untuk gerakin kursor, ketuk 2 jari untuk klik kanan. Cubit / ketuk 2× / tombol − + untuk zoom (saat zoom, geser 1 jari menggeser gambar, bukan kursor). Foto diam — bukan video live, gambar refresh otomatis setelah tiap aksi.")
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
///
/// v1.6.9: gambar dibungkus UIScrollView — ini memperbaiki dua hal
/// sekaligus: (1) ukuran gambar dipaksa pas lebar layar
/// (UIImageView mentah ukurannya ikut piksel gambar dan meluber
/// keluar layar), (2) zoom: cubit (pinch) 1–4×, ketuk 2× untuk
/// zoom 2×, tombol −/+ dari SwiftUI lewat binding zoomScale.
/// Saat zoom, geser 1 jari menggeser gambar; saat zoom 1, geser
/// 1 jari menggerakkan kursor Mac. Zoom bertahan saat gambar
/// refresh (tidak di-reset ke 1).
private struct InteractiveScreenshotView: UIViewRepresentable {
    var uiImage: UIImage
    @Binding var zoomScale: CGFloat
    var onTap: (Double, Double, String) -> Void
    var onMove: (Double, Double) -> Void
    var onDragEnd: () -> Void

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.delegate = context.coordinator
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.bouncesZoom = true
        let imageView = UIImageView(image: uiImage)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scroll.addSubview(imageView)
        context.coordinator.scrollView = scroll
        context.coordinator.imageView = imageView
        context.coordinator.zoomScale = $zoomScale
        let tap1 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap1(_:)))
        tap1.numberOfTapsRequired = 1
        tap1.numberOfTouchesRequired = 1
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1
        // Ketuk 2× tidak boleh ikut mengirim klik kiri.
        tap1.require(toFail: doubleTap)
        let tap2 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap2(_:)))
        tap2.numberOfTouchesRequired = 2
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        imageView.addGestureRecognizer(tap1)
        imageView.addGestureRecognizer(doubleTap)
        imageView.addGestureRecognizer(tap2)
        imageView.addGestureRecognizer(pan)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let c = context.coordinator
        c.scrollView = scroll
        c.onTap = onTap
        c.onMove = onMove
        c.onDragEnd = onDragEnd
        c.zoomScale = $zoomScale
        c.imageView?.image = uiImage
        c.layoutImageView()
        // Tombol −/+ mengubah binding -> terapkan ke scroll view.
        if abs(scroll.zoomScale - zoomScale) > 0.01 {
            scroll.setZoomScale(zoomScale, animated: true)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
        weak var scrollView: UIScrollView?
        weak var imageView: UIImageView?
        var zoomScale: Binding<CGFloat> = .constant(1)
        var onTap: ((Double, Double, String) -> Void)?
        var onMove: ((Double, Double) -> Void)?
        var onDragEnd: (() -> Void)?

        /// Pasang ukuran image view = lebar scroll view × rasio
        /// gambar. Dipanggil tiap updateUIView (layout awal,
        /// rotasi, gambar baru). Pakai `bounds` (bukan `frame`)
        /// supaya aman saat transform zoom aktif; contentSize
        /// dihitung dengan zoomScale supaya area scroll-nya benar.
        func layoutImageView() {
            guard let scroll = scrollView, let imageView = imageView,
                  let image = imageView.image else { return }
            let w = scroll.bounds.width
            guard w > 0 else { return }
            let h = w * image.size.height / image.size.width
            imageView.bounds = CGRect(x: 0, y: 0, width: w, height: h)
            scroll.contentSize = CGSize(width: w * scroll.zoomScale, height: h * scroll.zoomScale)
            centerImageView()
        }

        /// Gambar yang lebih kecil dari scroll view ditempel ke
        /// tengah, bukan ke pojok kiri atas. (Resep standar Apple:
        /// `frame` sudah termasuk transform zoom, jadi aman.)
        private func centerImageView() {
            guard let scroll = scrollView, let imageView = imageView else { return }
            let boundsSize = scroll.bounds.size
            var frame = imageView.frame
            if frame.width < boundsSize.width {
                frame.origin.x = (boundsSize.width - frame.width) / 2
            } else {
                frame.origin.x = 0
            }
            if frame.height < boundsSize.height {
                frame.origin.y = (boundsSize.height - frame.height) / 2
            } else {
                frame.origin.y = 0
            }
            imageView.frame = frame
        }

        // MARK: - UIScrollViewDelegate

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            centerImageView()
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            // Cubit selesai -> sinkronkan label % di SwiftUI.
            zoomScale.wrappedValue = scrollView.zoomScale
        }

        // MARK: - UIGestureRecognizerDelegate

        /// Pan 1 jari harus jalan bareng pan-nya scroll view:
        /// saat zoom 1 scroll view tidak menggeser apa-apa, jadi
        /// drag diteruskan ke server sebagai gerak kursor; saat
        /// zoom, drag digeserkan scroll view (pan kita abaikan).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        /// Titik sentuh -> fraksi gambar (0...1). location(in:)
        /// sudah dalam koordinat lokal image view, jadi benar
        /// juga saat gambar sedang di-zoom.
        private func fraction(at point: CGPoint) -> (Double, Double)? {
            guard let imageView = imageView, let image = imageView.image else { return nil }
            let bounds = imageView.bounds.size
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
            guard let imageView = imageView,
                  let (fx, fy) = fraction(at: g.location(in: imageView)) else { return }
            onTap?(fx, fy, "left")
        }

        @objc func tap2(_ g: UITapGestureRecognizer) {
            guard let imageView = imageView,
                  let (fx, fy) = fraction(at: g.location(in: imageView)) else { return }
            onTap?(fx, fy, "right")
        }

        /// Ketuk 2×: zoom 2× di titik ketuk, atau balik ke 1×.
        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let scroll = scrollView, let imageView = imageView else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = g.location(in: imageView)
                let w = scroll.bounds.width / 2
                let h = scroll.bounds.height / 2
                scroll.zoom(to: CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h), animated: true)
            }
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let scroll = scrollView, let imageView = imageView else { return }
            // Saat zoom, drag menggeser gambar (scroll view) —
            // jangan kirim ke server dan jangan refresh (refresh
            // akan mengganti gambar di tengah zoom).
            guard scroll.zoomScale <= 1.01 else { return }
            switch g.state {
            case .changed:
                if let (fx, fy) = fraction(at: g.location(in: imageView)) {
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
