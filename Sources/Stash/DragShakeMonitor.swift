import AppKit
import QuartzCore
import os

private let log = Logger(subsystem: "app.stash.shelf", category: "shake")

/// Watches the mouse system-wide. When a drag session is running (the shared drag
/// pasteboard changed after mouse-down) and the cursor is shaken, fires `onShake`.
///
/// Uses only mouse-button monitors + polling of `NSEvent.mouseLocation`, so it needs
/// neither Accessibility nor Input Monitoring permission.
@MainActor
final class DragShakeMonitor {
    var onShake: ((NSPoint) -> Void)?
    var onDragEnded: (() -> Void)?

    private var monitors: [Any] = []
    private var timer: Timer?
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var baselineChangeCount = 0
    private var dragDetected = false
    private var dragAcceptable = false
    private var dragStartedAt: CFTimeInterval = 0
    private var fired = false
    private var detector = ShakeDetector()

    func start() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let type = event.type
            MainActor.assumeIsolated { self?.handle(type) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func handle(_ type: NSEvent.EventType) {
        switch type {
        case .leftMouseDown: beginTracking()
        case .leftMouseUp: endTracking()
        default: break
        }
    }

    private func beginTracking() {
        stopTimer()
        baselineChangeCount = dragPasteboard.changeCount
        dragDetected = false
        dragAcceptable = false
        fired = false
        detector.configure(AppSettings.shared.sensitivity.params)

        let t = Timer(timeInterval: 1.0 / 90.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        // Mouse released somewhere we did not get an event for.
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            endTracking()
            return
        }
        let now = CACurrentMediaTime()
        if !dragDetected {
            guard dragPasteboard.changeCount != baselineChangeCount else { return }
            dragDetected = true
            dragStartedAt = now
            log.notice("drag started, types=\(self.typeList, privacy: .public)")
        }
        // The source app may fill the pasteboard a beat after the drag starts —
        // keep re-checking instead of judging once.
        if !dragAcceptable {
            dragAcceptable = !(dragPasteboard.types ?? []).isEmpty
            if !dragAcceptable && now - dragStartedAt > 2 { return }
        }

        let point = NSEvent.mouseLocation
        // Feed samples even before the content is known so the motion history is complete.
        let shaken = detector.feed(point, at: now)
        guard dragAcceptable, !fired, AppSettings.shared.shakeEnabled else { return }
        if shaken {
            fired = true
            log.notice("shake detected at \(point.x), \(point.y)")
            onShake?(point)
        }
    }

    private func endTracking() {
        let wasDragging = dragDetected
        stopTimer()
        dragDetected = false
        if wasDragging {
            log.notice("drag ended")
            onDragEnded?()
        }
    }

    private var typeList: String {
        (dragPasteboard.types ?? []).map(\.rawValue).prefix(8).joined(separator: ", ")
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}

/// Direction-agnostic shake detector. A "stroke" grows while the cursor moves away
/// from its anchor; turning back by more than ~120° after a long-enough stroke is a
/// reversal. N reversals inside the time window = shake. Works for horizontal,
/// vertical, diagonal and slightly circular shakes alike.
struct ShakeDetector {
    struct Params {
        var reversals: Int
        var minStroke: CGFloat     // stroke length (pt) before a turn counts
        var minBacktrack: CGFloat  // how far back (pt) the cursor must come
        var window: TimeInterval
        var maxStrokeTime: TimeInterval = 0.45 // slower swings are wandering, not shaking
    }

    private var params = Params(reversals: 3, minStroke: 22, minBacktrack: 14, window: 1.0)
    private var anchor: CGPoint?
    private var anchorTime: TimeInterval = 0
    private var far = CGPoint.zero
    private var farTime: TimeInterval = 0
    private var last = CGPoint.zero
    private var reversals: [TimeInterval] = []

    mutating func configure(_ p: Params) {
        params = p
        anchor = nil
        reversals = []
    }

    mutating func feed(_ p: CGPoint, at t: TimeInterval) -> Bool {
        guard let a = anchor else {
            anchor = p
            anchorTime = t
            far = p
            farTime = t
            last = p
            return false
        }
        // Ignore sub-pixel jitter.
        guard hypot(p.x - last.x, p.y - last.y) >= 0.5 else { return check(t) }
        last = p

        let sx = far.x - a.x, sy = far.y - a.y
        let strokeLen = hypot(sx, sy)
        if hypot(p.x - a.x, p.y - a.y) >= strokeLen {
            far = p // still moving away from the anchor
            farTime = t
            return check(t)
        }
        let bx = p.x - far.x, by = p.y - far.y
        let backLen = hypot(bx, by)
        if strokeLen >= params.minStroke && backLen >= params.minBacktrack {
            let cos = (bx * sx + by * sy) / (backLen * strokeLen)
            if cos < -0.5 {
                if farTime - anchorTime <= params.maxStrokeTime {
                    reversals.append(t)
                } else {
                    reversals.removeAll() // a slow swing breaks the chain
                }
                anchor = far
                anchorTime = farTime
                far = p
                farTime = t
            }
        }
        return check(t)
    }

    private mutating func check(_ t: TimeInterval) -> Bool {
        reversals.removeAll { t - $0 > params.window }
        return reversals.count >= params.reversals
    }
}
