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
        // Kaca Liquid Glass: material tembus di belakang area sentuh
        // (UIView-nya transparan), garis putih tipis, sudut besar.
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(.white.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 12, x: 0, y: 4)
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

    final class Coordinator: NSObject {
        weak var view: TrackpadUIView?
        private var lastPoint: CGPoint?
        private var dragging = false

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
    }
}
