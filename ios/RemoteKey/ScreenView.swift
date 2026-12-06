import SwiftUI
import UIKit

/// Tab Layar (v1.6.0, interaktif sejak v1.6.8, zoom sejak v1.6.9,
/// scroll 2 jari + ketik langsung + kursor live + layar penuh
/// sejak v1.6.13):
/// lihat screenshot layar Mac di iPhone — dan kendalikan: ketuk
/// gambar untuk klik di titik itu (keyboard langsung muncul buat
/// ketik di kolom itu), geser untuk gerakin kursor (tanda kursor
/// tampil langsung di gambar), ketuk 2 jari untuk klik kanan,
/// geser 2 jari untuk scroll layar Mac. Gambar refresh otomatis
/// setelah tiap aksi.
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
    /// v1.6.13: token fokus kolom ketik (naik tiap ketuk kiri di
    /// gambar -> keyboard muncul) + mode layar penuh.
    @State private var typeFocusToken = 0
    @State private var isFullscreen = false

    var body: some View {
        ScrollView {
        VStack(spacing: 12) {
            if let data = transport.screenshotData,
               let uiImage = UIImage(data: data) {
                InteractiveScreenshotView(
                    uiImage: uiImage,
                    zoomScale: $zoomScale,
                    onTap: { fx, fy, button in
                        transport.screenTap(x: fx, y: fy, button: button)
                        // v1.6.13: ketuk kiri = klik + keyboard muncul
                        // (kolom ketik di bawah gambar langsung fokus
                        // — ketik URL dsb. tanpa pindah tab). Tutup
                        // keyboard via tombol Selesai di atasnya.
                        if button == "left" { typeFocusToken += 1 }
                    },
                    onMove: { fx, fy in transport.screenMove(x: fx, y: fy) },
                    onScroll: { dx, dy in transport.scroll(dx: dx, dy: dy) },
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
                // v1.6.13: + tombol layar penuh (⛶) di ujung baris.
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
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        isFullscreen = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.headline)
                    }
                }
                .buttonStyle(.bordered)

                // v1.6.13: ketik langsung di tab Layar — kolom ini
                // fokus otomatis tiap ketuk kiri di gambar (misal
                // ketuk kolom URL Chrome -> keyboard muncul, ketik
                // langsung di sini, Enter buat buka).
                NativeTypeView(
                    isConnected: transport.isConnected,
                    onText: { text in transport.sendText(text) },
                    onMessage: { msg in transport.send(msg) },
                    autoFocus: false,
                    focusToken: $typeFocusToken,
                    macTextFocus: transport.macTextFocus,
                    macFrontApp: transport.macFrontApp
                )
            } else if let err = transport.screenshotError {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(LiquidGlass.searching)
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

            Text("Ketuk gambar untuk klik + keyboard muncul, geser untuk gerakin kursor, ketuk 2 jari untuk klik kanan, geser 2 jari untuk scroll layar Mac. Cubit / ketuk 2× / tombol − + untuk zoom (saat zoom, geser 1 jari menggeser gambar, bukan kursor), tombol ⛶ untuk layar penuh. Foto diam — bukan video live, gambar refresh otomatis setelah tiap aksi.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        }
        .onAppear {
            if transport.screenshotData == nil && transport.isConnected {
                transport.requestScreenshot()
            }
        }
        .fullScreenCover(isPresented: $isFullscreen) {
            FullscreenScreenView(
                transport: transport,
                zoomScale: $zoomScale,
                typeFocusToken: $typeFocusToken,
                isPresented: $isFullscreen
            )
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
    var onScroll: (Int, Int) -> Void
    var onDragEnd: () -> Void

    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.delegate = context.coordinator
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.bouncesZoom = true
        // v1.6.13: pan-nya scroll view hanya 1 jari (geser gambar
        // saat zoom) — geser 2 jari jadi milik scrollPan kita.
        scroll.panGestureRecognizer.maximumNumberOfTouches = 1
        let imageView = UIImageView(image: uiImage)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scroll.addSubview(imageView)
        context.coordinator.scrollView = scroll
        context.coordinator.imageView = imageView
        context.coordinator.zoomScale = $zoomScale
        // v1.6.13: tanda kursor live — panah kecil di titik sentuh,
        // supaya kursor Mac kelihatan bergerak di gambar selagi
        // di-geser (fotonya sendiri baru refresh setelah drag).
        let dot = UIImageView(image: UIImage(systemName: "cursorarrow"))
        dot.tintColor = .white
        dot.contentMode = .scaleAspectFit
        dot.frame = CGRect(x: 0, y: 0, width: 24, height: 24)
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.9
        dot.layer.shadowRadius = 2
        dot.layer.shadowOffset = CGSize(width: 0, height: 1)
        dot.isHidden = true
        imageView.addSubview(dot)
        context.coordinator.cursorDot = dot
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
        // v1.6.13: geser 2 jari = scroll layar Mac.
        let scrollPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.scrollPan(_:)))
        scrollPan.minimumNumberOfTouches = 2
        scrollPan.maximumNumberOfTouches = 2
        scrollPan.delegate = context.coordinator
        imageView.addGestureRecognizer(tap1)
        imageView.addGestureRecognizer(doubleTap)
        imageView.addGestureRecognizer(tap2)
        imageView.addGestureRecognizer(pan)
        imageView.addGestureRecognizer(scrollPan)
        return scroll
    }

    func updateUIView(_ scroll: UIScrollView, context: Context) {
        let c = context.coordinator
        c.scrollView = scroll
        c.onTap = onTap
        c.onMove = onMove
        c.onScroll = onScroll
        c.onDragEnd = onDragEnd
        c.zoomScale = $zoomScale
        c.imageView?.image = uiImage
        // Foto baru datang -> kursor asli Mac sudah ada di foto,
        // tanda kursor live disembunyikan lagi.
        c.cursorDot?.isHidden = true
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
        weak var cursorDot: UIImageView?
        var zoomScale: Binding<CGFloat> = .constant(1)
        var onTap: ((Double, Double, String) -> Void)?
        var onMove: ((Double, Double) -> Void)?
        var onScroll: ((Int, Int) -> Void)?
        var onDragEnd: (() -> Void)?
        private var lastScrollPoint: CGPoint?

        /// v1.6.13: tunjukkan tanda kursor di titik sentuh (posisi
        /// absolut = posisi kursor Mac saat ini).
        private func showCursor(at point: CGPoint) {
            cursorDot?.center = point
            cursorDot?.isHidden = false
        }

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
            // Tanda kursor tetap seukuran layar walau gambar di-zoom.
            cursorDot?.transform = CGAffineTransform(scaleX: 1 / scrollView.zoomScale, y: 1 / scrollView.zoomScale)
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
            showCursor(at: g.location(in: imageView))
            onTap?(fx, fy, "left")
        }

        @objc func tap2(_ g: UITapGestureRecognizer) {
            guard let imageView = imageView,
                  let (fx, fy) = fraction(at: g.location(in: imageView)) else { return }
            showCursor(at: g.location(in: imageView))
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
                    showCursor(at: g.location(in: imageView))
                    onMove?(fx, fy)
                }
            case .ended, .cancelled:
                onDragEnd?()
            default:
                break
            }
        }

        /// v1.6.13: geser 2 jari = scroll layar Mac (arah natural
        /// seperti trackpad: geser ke atas = scroll ke bawah).
        /// Skala delta jari ×2.0, sama dengan trackpad. Jalan di
        /// semua zoom (bukan navigasi gambar). Setelah drag, foto
        /// di-refresh supaya isi yang sudah di-scroll kelihatan.
        @objc func scrollPan(_ g: UIPanGestureRecognizer) {
            guard let imageView = imageView else { return }
            switch g.state {
            case .began:
                lastScrollPoint = g.location(in: imageView)
            case .changed:
                guard let last = lastScrollPoint else { return }
                let point = g.location(in: imageView)
                let dx = Int((point.x - last.x) * 2.0)
                let dy = Int((point.y - last.y) * 2.0)
                if dx != 0 || dy != 0 {
                    onScroll?(dx, dy)
                }
                lastScrollPoint = point
            case .ended, .cancelled:
                lastScrollPoint = nil
                onDragEnd?()
            default:
                break
            }
        }
    }
}

/// v1.6.13: tab Layar mode layar penuh — hanya gambar Mac + tombol
/// mengambang (keyboard, tutup). Gestur sama seperti mode normal
/// (ketuk = klik + keyboard, geser = kursor, 2 jari = klik kanan /
/// scroll, cubit / ketuk 2× = zoom). Kolom ketik muncul sebagai bar
/// bawah saat dibutuhkan (ketuk kolom URL dsb. atau tombol ⌨️).
private struct FullscreenScreenView: View {
    @ObservedObject var transport: TransportManager
    @Binding var zoomScale: CGFloat
    @Binding var typeFocusToken: Int
    @Binding var isPresented: Bool
    @State private var showTypeBar = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                if let data = transport.screenshotData,
                   let uiImage = UIImage(data: data) {
                    // Gambar dipaskan ke lebar DAN tinggi layar
                    // (portrait maupun landscape) — bukan cuma lebar.
                    GeometryReader { geo in
                        let ratio = uiImage.size.width / uiImage.size.height
                        let w = min(geo.size.width, geo.size.height * ratio)
                        let h = w / ratio
                        InteractiveScreenshotView(
                            uiImage: uiImage,
                            zoomScale: $zoomScale,
                            onTap: { fx, fy, button in
                                transport.screenTap(x: fx, y: fy, button: button)
                                if button == "left" {
                                    showTypeBar = true
                                    typeFocusToken += 1
                                }
                            },
                            onMove: { fx, fy in transport.screenMove(x: fx, y: fy) },
                            onScroll: { dx, dy in transport.scroll(dx: dx, dy: dy) },
                            onDragEnd: { transport.screenDragEnded() }
                        )
                        .frame(width: w, height: h)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                } else {
                    Spacer()
                    Text("Belum ada gambar layar Mac")
                        .foregroundColor(.secondary)
                    Button("Segarkan Layar") { transport.requestScreenshot() }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 8)
                    Spacer()
                }
                if showTypeBar {
                    NativeTypeView(
                        isConnected: transport.isConnected,
                        onText: { text in transport.sendText(text) },
                        onMessage: { msg in transport.send(msg) },
                        autoFocus: false,
                        focusToken: $typeFocusToken,
                        macTextFocus: transport.macTextFocus,
                        macFrontApp: transport.macFrontApp
                    )
                    .padding()
                    // Bar dilepas dari hierarchy -> keyboard ikut
                    // tertutup sendiri (field resign first responder).
                }
            }
            // Tombol mengambang di pojok kanan atas.
            VStack {
                HStack(spacing: 12) {
                    Spacer()
                    Button {
                        showTypeBar.toggle()
                        if showTypeBar { typeFocusToken += 1 }
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    Button {
                        isPresented = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                }
                .padding()
                Spacer()
            }
        }
        .statusBar(hidden: true)
        .onAppear {
            if transport.screenshotData == nil && transport.isConnected {
                transport.requestScreenshot()
            }
        }
    }
}
