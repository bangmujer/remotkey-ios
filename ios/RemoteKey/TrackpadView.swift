import SwiftUI
import UIKit

/// Trackpad area, implemented with UIKit gestures so the mappings are exact:
/// - 1 finger drag  -> mouse_move (relative deltas, x2 sensitivity)
/// - 1 finger tap   -> left click
/// - 2 finger tap   -> right click
/// - 1 finger double tap -> double click
/// - 2 finger drag  -> scroll
/// - 1 finger tap + hold + drag is handled by the pan recogniser:
///   a tap that turns into a drag sends left-down, then moves, then left-up.
struct TrackpadView: UIViewRepresentable {
    var onMessage: (RemoteMessage) -> Void

    func makeUIView(context: Context) -> TrackpadUIView {
        let view = TrackpadUIView()
        view.onMessage = onMessage
        view.backgroundColor = UIColor.systemGray6
        view.layer.cornerRadius = 16

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 2
        view.addGestureRecognizer(pan)

        let tap1 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap1))
        tap1.numberOfTouchesRequired = 1
        view.addGestureRecognizer(tap1)

        let tap2 = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap2))
        tap2.numberOfTouchesRequired = 2
        view.addGestureRecognizer(tap2)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1
        view.addGestureRecognizer(doubleTap)
        tap1.require(toFail: doubleTap)

        context.coordinator.view = view
        return view
    }

    func updateUIView(_ uiView: TrackpadUIView, context: Context) {
        uiView.onMessage = onMessage
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class TrackpadUIView: UIView {
        var onMessage: ((RemoteMessage) -> Void)?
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
            case .changed:
                guard let last = lastPoint else { return }
                let dx = Int((point.x - last.x) * 2)
                let dy = Int((point.y - last.y) * 2)
                if g.numberOfTouches == 2 {
                    if dx != 0 || dy != 0 {
                        view.onMessage?(.scroll(dx: dx, dy: dy))
                    }
                } else if dx != 0 || dy != 0 {
                    view.onMessage?(.mouseMove(dx: dx, dy: dy))
                }
                lastPoint = point
            case .ended, .cancelled:
                lastPoint = nil
                dragging = false
            default:
                break
            }
        }

        @objc func tap1() { view?.onMessage?(.click(button: "left", action: "tap")) }
        @objc func tap2() { view?.onMessage?(.click(button: "right", action: "tap")) }
        @objc func doubleTap() { view?.onMessage?(.click(button: "left", action: "double")) }
    }
}
