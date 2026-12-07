import SwiftUI
import UIKit

/// Trackpad area, implemented with UIKit gestures so the mappings are exact:
/// - 1 finger drag  -> mouse_move (relative deltas, x2 * sensitivity)
/// - 1 finger tap   -> left click
/// - 2 finger tap   -> right click
/// - 1 finger double tap -> double click
/// - 2 finger drag  -> scroll (also scaled by sensitivity)
/// - 1 finger tap + hold + drag is handled by the pan recogniser:
///   a tap that turns into a drag sends left-down, then moves, then left-up.
///
/// v1.1: a visible cursor dot follows the finger inside the trackpad
/// (previously the area looked empty/broken even though it worked),
/// and the sensitivity setting scales move + scroll deltas.
struct TrackpadView: View {
    var sensitivity: Double
    var onMessage: (RemoteMessage) -> Void

    @State private var cursor: CGPoint?

    var body: some View {
        ZStack {
            TrackpadPad(
                sensitivity: sensitivity,
                onMessage: onMessage,
                onCursor: { point in cursor = point },
                onCursorEnd: { cursor = nil }
            )
            // Hint saat belum disentuh — area tidak terlihat kosong.
            if cursor == nil {
                VStack(spacing: 6) {
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("Geser di sini untuk menggerakkan kursor")
                        .font(.caption)
                        .foregroundColor(.secondary.opacity(0.7))
                }
            }
            if let cursor {
                Circle()
                    .fill(LiquidGlass.accent)
                    .frame(width: 14, height: 14)
                    .position(cursor)
                Circle()
                    .stroke(Color.white, lineWidth: 2)
                    .frame(width: 22, height: 22)
                    .position(cursor)
            }
        }
        // v2: kartu datar #1C1C1E, sudut 12 — tanpa material, tanpa garis.
        .background(LiquidGlass.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct TrackpadPad: UIViewRepresentable {
    var sensitivity: Double
    var onMessage: (RemoteMessage) -> Void
    var onCursor: (CGPoint) -> Void
    var onCursorEnd: () -> Void

    func makeUIView(context: Context) -> TrackpadUIView {
        let view = TrackpadUIView()
        view.onMessage = onMessage
        view.sensitivity = sensitivity
        view.onCursor = onCursor
        view.onCursorEnd = onCursorEnd
        // Transparan supaya material kaca SwiftUI di belakangnya
        // yang terlihat; sudut mengikuti kartu kaca (24).
        view.backgroundColor = .clear
        view.layer.cornerRadius = 24

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 2
        // v1.8.2: pan + pinch HARUS boleh jalan bareng (delegate di
        // bawah). Tanpa itu, begitu 2 jari menyentuh, pinch langsung
        // "menang" dan pan gagal — drag 2 jari tidak pernah sampai
        // ke handler, jadi scroll tidak pernah terkirim.
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)

        let tap1 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap1(_:)))
        tap1.numberOfTouchesRequired = 1
        view.addGestureRecognizer(tap1)

        let tap2 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap2(_:)))
        tap2.numberOfTouchesRequired = 2
        view.addGestureRecognizer(tap2)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1
        view.addGestureRecognizer(doubleTap)
        tap1.require(toFail: doubleTap)

        // v1.6.0: 3 jari — swipe = Mission Control / ganti desktop.
        // (Pan biasa max 2 jari, jadi tidak bentrok.)
        let pan3 = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan3(_:)))
        pan3.minimumNumberOfTouches = 3
        pan3.maximumNumberOfTouches = 3
        view.addGestureRecognizer(pan3)

        // v1.6.0: pinch = zoom (Cmd + / Cmd -).
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)

        context.coordinator.view = view
        return view
    }

    func updateUIView(_ uiView: TrackpadUIView, context: Context) {
        uiView.onMessage = onMessage
        uiView.sensitivity = sensitivity
        uiView.onCursor = onCursor
        uiView.onCursorEnd = onCursorEnd
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class TrackpadUIView: UIView {
        var onMessage: ((RemoteMessage) -> Void)?
        var sensitivity: Double = 1.0
        var onCursor: ((CGPoint) -> Void)?
        var onCursorEnd: (() -> Void)?
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var view: TrackpadUIView?
        private var lastPoint: CGPoint?
        private var dragging = false

        /// v1.8.2: pan dan pinch harus dikenali bersamaan. Tanpa ini
        /// pinch (2 jari) selalu mengalahkan pan begitu jari kedua
        /// menyentuh — drag 2 jari mati dan scroll tidak jalan.
        /// Pinch hanya bereaksi saat jarak jari berubah >25%, jadi
        /// drag 2 jari biasa tidak akan ikut men-zoom.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view = view else { return }
            let point = g.location(in: view)
            switch g.state {
            case .began:
                lastPoint = point
                // 2 fingers = scroll, 1 finger that moves = plain move
                // (a drag that starts as a tap is a click-drag: handled by
                // the tap recogniser failing first; keep it simple: move only)
                dragging = true
                view.onCursor?(point)
            case .changed:
                guard let last = lastPoint else { return }
                // Base x2 (as before) scaled by the sensitivity setting.
                let scale = 2.0 * max(view.sensitivity, 0.1)
                let dx = Int((point.x - last.x) * scale)
                let dy = Int((point.y - last.y) * scale)
                if g.numberOfTouches == 2 {
                    if dx != 0 || dy != 0 {
                        view.onMessage?(.scroll(dx: dx, dy: dy))
                    }
                } else if dx != 0 || dy != 0 {
                    view.onMessage?(.mouseMove(dx: dx, dy: dy))
                }
                lastPoint = point
                view.onCursor?(point)
            case .ended, .cancelled:
                lastPoint = nil
                dragging = false
                view.onCursorEnd?()
            default:
                break
            }
        }

        /// Flash the cursor at the tap point, then hide it.
        private func flashCursor(at point: CGPoint) {
            view?.onCursor?(point)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.view?.onCursorEnd?()
            }
        }

        @objc func tap1(_ g: UITapGestureRecognizer) {
            if let view = view { flashCursor(at: g.location(in: view)) }
            view?.onMessage?(.click(button: "left", action: "tap"))
        }

        @objc func tap2(_ g: UITapGestureRecognizer) {
            if let view = view { flashCursor(at: g.location(in: view)) }
            view?.onMessage?(.click(button: "right", action: "tap"))
        }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            if let view = view { flashCursor(at: g.location(in: view)) }
            view?.onMessage?(.click(button: "left", action: "double"))
        }

        // MARK: - v1.6.0: gesture 3 jari + pinch

        private func sendKey(code: Int, mods: [String]) {
            view?.onMessage?(.key(code: code, down: true, mods: mods))
            view?.onMessage?(.key(code: code, down: false, mods: mods))
        }

        /// 3-finger swipe — sekali per gesture, setelah melewati
        /// ambang 40pt supaya gerakan kecil tidak ketrigger.
        private var pan3Fired = false

        @objc func pan3(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                pan3Fired = false
            case .changed:
                guard !pan3Fired else { return }
                let v = g.translation(in: view)
                guard abs(v.x) > 40 || abs(v.y) > 40 else { return }
                pan3Fired = true
                if abs(v.x) > abs(v.y) {
                    // Kiri/kanan = ganti desktop (Ctrl + panah):
                    // swipe kiri -> desktop kanan, swipe kanan -> kiri.
                    sendKey(code: v.x < 0 ? 124 : 123, mods: ["ctrl"])
                } else if v.y < 0 {
                    // Ke atas = Mission Control (Ctrl + atas).
                    sendKey(code: 126, mods: ["ctrl"])
                } else {
                    // Ke bawah = App Exposé (Ctrl + bawah).
                    sendKey(code: 125, mods: ["ctrl"])
                }
            case .ended, .cancelled:
                pan3Fired = false
            default:
                break
            }
        }

        /// Pinch — tiap 25% perubahan skala kirim satu langkah zoom.
        private var lastPinchScale: CGFloat = 1.0

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began:
                lastPinchScale = 1.0
            case .changed:
                let delta = g.scale / lastPinchScale
                if delta > 1.25 {
                    lastPinchScale = g.scale
                    sendKey(code: 24, mods: ["cmd"]) // Cmd + = (zoom in)
                } else if delta < 0.8 {
                    lastPinchScale = g.scale
                    sendKey(code: 27, mods: ["cmd"]) // Cmd + - (zoom out)
                }
            default:
                break
            }
        }
    }
}
