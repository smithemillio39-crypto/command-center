import SwiftUI
import UIKit
import GameController

// MARK: - Windows virtual-key codes

enum KeyMap {
    /// Modifier keys are sent as keys of their own, so Ctrl+C and Shift+click work.
    static func modifierVk(_ usage: UIKeyboardHIDUsage) -> Int? {
        switch usage {
        case .keyboardLeftControl: return 0xA2
        case .keyboardRightControl: return 0xA3
        case .keyboardLeftShift: return 0xA0
        case .keyboardRightShift: return 0xA1
        case .keyboardLeftAlt: return 0xA4
        case .keyboardRightAlt: return 0xA5
        case .keyboardLeftGUI: return 0x5B
        case .keyboardRightGUI: return 0x5C
        default: return nil
        }
    }

    static func vk(_ usage: UIKeyboardHIDUsage) -> Int? {
        switch usage {
        case .keyboardA: return 0x41
        case .keyboardB: return 0x42
        case .keyboardC: return 0x43
        case .keyboardD: return 0x44
        case .keyboardE: return 0x45
        case .keyboardF: return 0x46
        case .keyboardG: return 0x47
        case .keyboardH: return 0x48
        case .keyboardI: return 0x49
        case .keyboardJ: return 0x4A
        case .keyboardK: return 0x4B
        case .keyboardL: return 0x4C
        case .keyboardM: return 0x4D
        case .keyboardN: return 0x4E
        case .keyboardO: return 0x4F
        case .keyboardP: return 0x50
        case .keyboardQ: return 0x51
        case .keyboardR: return 0x52
        case .keyboardS: return 0x53
        case .keyboardT: return 0x54
        case .keyboardU: return 0x55
        case .keyboardV: return 0x56
        case .keyboardW: return 0x57
        case .keyboardX: return 0x58
        case .keyboardY: return 0x59
        case .keyboardZ: return 0x5A
        case .keyboard1: return 0x31
        case .keyboard2: return 0x32
        case .keyboard3: return 0x33
        case .keyboard4: return 0x34
        case .keyboard5: return 0x35
        case .keyboard6: return 0x36
        case .keyboard7: return 0x37
        case .keyboard8: return 0x38
        case .keyboard9: return 0x39
        case .keyboard0: return 0x30
        case .keyboardReturnOrEnter: return 0x0D
        case .keyboardEscape: return 0x1B
        case .keyboardDeleteOrBackspace: return 0x08
        case .keyboardTab: return 0x09
        case .keyboardSpacebar: return 0x20
        case .keyboardHyphen: return 0xBD
        case .keyboardEqualSign: return 0xBB
        case .keyboardOpenBracket: return 0xDB
        case .keyboardCloseBracket: return 0xDD
        case .keyboardBackslash: return 0xDC
        case .keyboardSemicolon: return 0xBA
        case .keyboardQuote: return 0xDE
        case .keyboardGraveAccentAndTilde: return 0xC0
        case .keyboardComma: return 0xBC
        case .keyboardPeriod: return 0xBE
        case .keyboardSlash: return 0xBF
        case .keyboardCapsLock: return 0x14
        case .keyboardF1: return 0x70
        case .keyboardF2: return 0x71
        case .keyboardF3: return 0x72
        case .keyboardF4: return 0x73
        case .keyboardF5: return 0x74
        case .keyboardF6: return 0x75
        case .keyboardF7: return 0x76
        case .keyboardF8: return 0x77
        case .keyboardF9: return 0x78
        case .keyboardF10: return 0x79
        case .keyboardF11: return 0x7A
        case .keyboardF12: return 0x7B
        case .keyboardInsert: return 0x2D
        case .keyboardHome: return 0x24
        case .keyboardPageUp: return 0x21
        case .keyboardDeleteForward: return 0x2E
        case .keyboardEnd: return 0x23
        case .keyboardPageDown: return 0x22
        case .keyboardRightArrow: return 0x27
        case .keyboardLeftArrow: return 0x25
        case .keyboardDownArrow: return 0x28
        case .keyboardUpArrow: return 0x26
        default: return nil
        }
    }
}

// MARK: - Live screen surface (touch + plugged-in mouse + wheel)

/// Covers the streamed PC image. Tap = left click, drag = move the PC cursor,
/// hold = right click. A mouse plugged into the iPhone moves the pointer over
/// this view: hover moves the PC cursor, click clicks, the wheel scrolls.
final class ScreenSurfaceView: UIView {
    var onMoveTo: ((Double, Double) -> Void)?
    var onClick: ((Int, Double, Double) -> Void)?
    var onScroll: ((Int) -> Void)?

    private var startPoint = CGPoint.zero
    private var moved = false
    private var longFired = false
    private var longTimer: Timer?
    private var lastMoveSent = Date.distantPast
    private var wheelRemainder: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        addGestureRecognizer(hover)

        let wheel = UIPanGestureRecognizer(target: self, action: #selector(handleWheel(_:)))
        wheel.allowedScrollTypesMask = .all
        wheel.maximumNumberOfTouches = 0
        wheel.cancelsTouchesInView = false
        wheel.delegate = self
        addGestureRecognizer(wheel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleHover(_ gesture: UIHoverGestureRecognizer) {
        guard gesture.state == .began || gesture.state == .changed else { return }
        // When a mouse is handled by GameController, it moves the cursor. Do not move twice.
        guard !HardwareInput.shared.mouseConnected else { return }
        let (x, y) = normalized(gesture.location(in: self))
        onMoveTo?(x, y)
    }

    @objc private func handleWheel(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed else { return }
        let delta = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        wheelRemainder += delta.y
        let step: CGFloat = 24
        while abs(wheelRemainder) >= step {
            let notch = wheelRemainder > 0 ? -1 : 1
            onScroll?(notch)
            wheelRemainder -= CGFloat(wheelRemainder > 0 ? 1 : -1) * step
        }
    }

    private func isPointerTouch(_ touch: UITouch) -> Bool {
        HardwareInput.shared.mouseConnected && touch.type != .direct
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, !isPointerTouch(touch) else { return }
        startPoint = touch.location(in: self)
        moved = false
        longFired = false
        longTimer?.invalidate()
        longTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: false) { [weak self] _ in
            guard let self, !self.moved else { return }
            self.longFired = true
            let (x, y) = self.normalized(self.startPoint)
            self.onClick?(2, x, y)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, !isPointerTouch(touch) else { return }
        let point = touch.location(in: self)
        let dx = point.x - startPoint.x
        let dy = point.y - startPoint.y
        if (dx * dx + dy * dy).squareRoot() > 8 {
            moved = true
            longTimer?.invalidate()
        }
        let now = Date()
        guard now.timeIntervalSince(lastMoveSent) > 0.03 else { return }
        lastMoveSent = now
        let (x, y) = normalized(point)
        onMoveTo?(x, y)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        longTimer?.invalidate()
        longTimer = nil
        guard let touch = touches.first, !isPointerTouch(touch) else { return }
        if !moved && !longFired {
            let (x, y) = normalized(touch.location(in: self))
            onClick?(1, x, y)
        }
        moved = false
        longFired = false
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        longTimer?.invalidate()
        longTimer = nil
        moved = false
        longFired = false
    }

    private func normalized(_ point: CGPoint) -> (Double, Double) {
        let width = max(bounds.width, 1)
        let height = max(bounds.height, 1)
        let x = min(1, max(0, point.x / width))
        let y = min(1, max(0, point.y / height))
        return (Double(x), Double(y))
    }
}

extension ScreenSurfaceView: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

// MARK: - Trackpad surface (relative movement, tap, two-finger scroll)

/// One finger drag moves the PC cursor by a relative step. Tap = left click.
/// Two fingers drag = scroll. Two-finger tap = right click. A wheel on a
/// plugged-in mouse also scrolls.
final class TrackpadSurfaceView: UIView, UIGestureRecognizerDelegate {
    var onMoveRel: ((Double, Double) -> Void)?
    var onClick: ((Int) -> Void)?
    var onScroll: ((Int) -> Void)?
    /// Pointer speed multiplier, changed by the "Send %" slider.
    var sensitivity: Double = 1.0

    private var lastPoint: CGPoint = .zero
    private var startPoint: CGPoint = .zero
    private var moved = false
    private var multi = false
    private var multiMoved = false
    private var lastCentroid: CGPoint = .zero
    private var scrollRemainder: CGFloat = 0
    private var wheelRemainder: CGFloat = 0
    private var lastMoveSent = Date.distantPast
    private var tracking = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
        accessibilityLabel = "PC trackpad"
        accessibilityHint = "Drag to move, tap to click, two fingers to scroll"

        let wheel = UIPanGestureRecognizer(target: self, action: #selector(handleWheel(_:)))
        wheel.allowedScrollTypesMask = .all
        wheel.maximumNumberOfTouches = 0
        wheel.cancelsTouchesInView = false
        wheel.delegate = self
        addGestureRecognizer(wheel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleWheel(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed else { return }
        let delta = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        wheelRemainder += delta.y
        let step: CGFloat = 20
        while abs(wheelRemainder) >= step {
            let notch = wheelRemainder > 0 ? -1 : 1
            onScroll?(notch)
            wheelRemainder -= CGFloat(notch) * step
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first(where: { !(HardwareInput.shared.mouseConnected && $0.type != .direct) }) else { return }
        tracking = true
        let active = activeTouches(event)
        if active.count >= 2 {
            multi = true
            multiMoved = false
            lastCentroid = centroid(active)
            scrollRemainder = 0
            return
        }
        multi = false
        moved = false
        startPoint = touch.location(in: self)
        lastPoint = startPoint
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let active = activeTouches(event)
        if multi || active.count >= 2 {
            multi = true
            let point = centroid(active)
            let dy = point.y - lastCentroid.y
            let dx = point.x - lastCentroid.x
            lastCentroid = point
            if abs(dy) > 1 || abs(dx) > 1 { multiMoved = true }
            scrollRemainder += dy
            let step: CGFloat = 22
            while abs(scrollRemainder) >= step {
                let notch = scrollRemainder > 0 ? 1 : -1
                onScroll?(notch)
                scrollRemainder -= CGFloat(notch) * step
            }
            return
        }

        guard tracking, let touch = touches.first(where: { !(HardwareInput.shared.mouseConnected && $0.type != .direct) }) else { return }
        let point = touch.location(in: self)
        let dx = point.x - lastPoint.x
        let dy = point.y - lastPoint.y
        lastPoint = point
        let totalX = point.x - startPoint.x
        let totalY = point.y - startPoint.y
        if (totalX * totalX + totalY * totalY).squareRoot() > 6 { moved = true }

        let now = Date()
        if now.timeIntervalSince(lastMoveSent) > 0.02 {
            lastMoveSent = now
            let factor = 2.4 * sensitivity
            onMoveRel?(Double(dx) * factor, Double(dy) * factor)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard tracking else { return }
        guard activeTouches(event).isEmpty else { return }
        if multi {
            if !multiMoved { onClick?(2) }
        } else if !moved {
            onClick?(1)
        }
        reset()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouches(event).isEmpty else { return }
        reset()
    }

    private func reset() {
        tracking = false
        moved = false
        multi = false
        multiMoved = false
        scrollRemainder = 0
    }

    private func activeTouches(_ event: UIEvent?) -> [UITouch] {
        (event?.allTouches ?? []).filter {
            $0.phase != .ended && $0.phase != .cancelled &&
                !(HardwareInput.shared.mouseConnected && $0.type != .direct)
        }
    }

    private func centroid(_ touches: [UITouch]) -> CGPoint {
        guard !touches.isEmpty else { return .zero }
        var sum = CGPoint.zero
        for touch in touches {
            let point = touch.location(in: self)
            sum.x += point.x
            sum.y += point.y
        }
        return CGPoint(x: sum.x / CGFloat(touches.count), y: sum.y / CGFloat(touches.count))
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

// MARK: - Scroll strip

/// The thin strip beside the trackpad. Drag up or down to scroll the PC.
final class ScrollStripView: UIView, UIGestureRecognizerDelegate {
    var onScroll: ((Int) -> Void)?

    private var lastY: CGFloat = 0
    private var remainder: CGFloat = 0
    private var wheelRemainder: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
        accessibilityLabel = "Scroll strip"
        accessibilityHint = "Drag up or down to scroll the PC"

        let wheel = UIPanGestureRecognizer(target: self, action: #selector(handleWheel(_:)))
        wheel.allowedScrollTypesMask = .all
        wheel.maximumNumberOfTouches = 0
        wheel.cancelsTouchesInView = false
        wheel.delegate = self
        addGestureRecognizer(wheel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleWheel(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed else { return }
        let delta = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        wheelRemainder += delta.y
        let step: CGFloat = 18
        while abs(wheelRemainder) >= step {
            let notch = wheelRemainder > 0 ? -1 : 1
            onScroll?(notch)
            wheelRemainder -= CGFloat(notch) * step
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        lastY = touch.location(in: self).y
        remainder = 0
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let y = touch.location(in: self).y
        let dy = y - lastY
        lastY = y
        remainder += dy
        let step: CGFloat = 20
        while abs(remainder) >= step {
            let notch = remainder > 0 ? -1 : 1
            onScroll?(notch)
            remainder -= CGFloat(notch) * step
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

// MARK: - Hardware keyboard capture

/// Becomes first responder and receives pressesBegan/Ended from a keyboard
/// plugged into the iPhone (or a Bluetooth keyboard).
extension Notification.Name {
    static let quackRefocusKeys = Notification.Name("quack.remote.refocusKeys")
}

final class KeyCaptureView: UIView {
    var onDown: ((UIKeyboardHIDUsage, String?) -> Void)?
    var onUp: ((UIKeyboardHIDUsage) -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(refocus),
                name: .quackRefocusKeys,
                object: nil
            )
            DispatchQueue.main.async { [weak self] in
                self?.becomeFirstResponder()
            }
        } else {
            NotificationCenter.default.removeObserver(self, name: .quackRefocusKeys, object: nil)
        }
    }

    @objc private func refocus() {
        DispatchQueue.main.async { [weak self] in
            self?.becomeFirstResponder()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key else { continue }
            handled = true
            onDown?(key.keyCode, key.characters)
        }
        if !handled { super.pressesBegan(presses, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key else { continue }
            handled = true
            onUp?(key.keyCode)
        }
        if !handled { super.pressesEnded(presses, with: event) }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key else { continue }
            handled = true
            onUp?(key.keyCode)
        }
        if !handled { super.pressesCancelled(presses, with: event) }
    }
}

// MARK: - SwiftUI wrappers

struct ScreenSurface: UIViewRepresentable {
    var onMoveTo: (Double, Double) -> Void
    var onClick: (Int, Double, Double) -> Void
    var onScroll: (Int) -> Void

    func makeUIView(context: Context) -> ScreenSurfaceView {
        let view = ScreenSurfaceView()
        view.onMoveTo = onMoveTo
        view.onClick = onClick
        view.onScroll = onScroll
        return view
    }

    func updateUIView(_ view: ScreenSurfaceView, context: Context) {
        view.onMoveTo = onMoveTo
        view.onClick = onClick
        view.onScroll = onScroll
    }
}

struct TrackpadSurface: UIViewRepresentable {
    var sensitivity: Double
    var onMoveRel: (Double, Double) -> Void
    var onClick: (Int) -> Void
    var onScroll: (Int) -> Void

    func makeUIView(context: Context) -> TrackpadSurfaceView {
        let view = TrackpadSurfaceView()
        view.sensitivity = sensitivity
        view.onMoveRel = onMoveRel
        view.onClick = onClick
        view.onScroll = onScroll
        return view
    }

    func updateUIView(_ view: TrackpadSurfaceView, context: Context) {
        view.sensitivity = sensitivity
        view.onMoveRel = onMoveRel
        view.onClick = onClick
        view.onScroll = onScroll
    }
}

struct ScrollStrip: UIViewRepresentable {
    var onScroll: (Int) -> Void

    func makeUIView(context: Context) -> ScrollStripView {
        let view = ScrollStripView()
        view.onScroll = onScroll
        return view
    }

    func updateUIView(_ view: ScrollStripView, context: Context) {
        view.onScroll = onScroll
    }
}

struct HardwareKeyCapture: UIViewRepresentable {
    var onDown: (UIKeyboardHIDUsage, String?) -> Void
    var onUp: (UIKeyboardHIDUsage) -> Void

    func makeUIView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.onDown = onDown
        view.onUp = onUp
        return view
    }

    func updateUIView(_ view: KeyCaptureView, context: Context) {
        view.onDown = onDown
        view.onUp = onUp
    }
}

// MARK: - Plugged-in mouse and keyboard (GameController)

/// Reads a mouse and a keyboard that are plugged into the iPhone or connected by
/// Bluetooth, through Apple's GameController framework. This works while the
/// live view is open, even when a button has focus.
final class HardwareInput {
    static let shared = HardwareInput()

    /// True while a mouse is handled here, so touch views do not act twice.
    private(set) var mouseConnected = false
    /// True while a keyboard is handled here, so key capture does not act twice.
    private(set) var keyboardConnected = false

    var sensitivity: Double = 1.0
    var onMoveRel: ((Double, Double) -> Void)?
    var onMouseButton: ((Int, Bool) -> Void)?
    var onKeyDown: ((UIKeyboardHIDUsage) -> Void)?
    var onKeyUp: ((UIKeyboardHIDUsage) -> Void)?

    private var mouse: GCMouse?
    private var keyboard: GCKeyboard?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: GCMouse.didConnectNotification, object: nil, queue: .main) { [weak self] note in
            if let mouse = note.object as? GCMouse { self?.attachMouse(mouse) }
        })
        observers.append(center.addObserver(forName: GCMouse.didDisconnectNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let mouse = note.object as? GCMouse, mouse === self.mouse else { return }
            self.mouse = nil
            self.mouseConnected = false
        })
        observers.append(center.addObserver(forName: GCKeyboard.didConnectNotification, object: nil, queue: .main) { [weak self] note in
            if let keyboard = note.object as? GCKeyboard { self?.attachKeyboard(keyboard) }
        })
        observers.append(center.addObserver(forName: GCKeyboard.didDisconnectNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let keyboard = note.object as? GCKeyboard, keyboard === self.keyboard else { return }
            self.keyboard = nil
            self.keyboardConnected = false
        })
        if let mouse = GCMouse.mice().first { attachMouse(mouse) }
        if let keyboard = GCKeyboard.coalesced { attachKeyboard(keyboard) }
    }

    func stop() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        mouse?.mouseInput?.mouseMovedHandler = nil
        mouse?.mouseInput?.leftButton.pressedChangedHandler = nil
        mouse?.mouseInput?.rightButton.pressedChangedHandler = nil
        keyboard?.keyboardInput?.keyChangedHandler = nil
        mouse = nil
        keyboard = nil
        mouseConnected = false
        keyboardConnected = false
        onMoveRel = nil
        onMouseButton = nil
        onKeyDown = nil
        onKeyUp = nil
    }

    private func attachMouse(_ mouse: GCMouse) {
        self.mouse = mouse
        mouseConnected = true
        guard let input = mouse.mouseInput else { return }

        input.mouseMovedHandler = { [weak self] _, dx, dy in
            guard let self else { return }
            let factor = 1.7 * self.sensitivity
            self.onMoveRel?(Double(dx) * factor, Double(dy) * factor)
        }
        input.leftButton.pressedChangedHandler = { [weak self] _, _, pressed in
            self?.onMouseButton?(1, pressed)
        }
        input.rightButton.pressedChangedHandler = { [weak self] _, _, pressed in
            self?.onMouseButton?(2, pressed)
        }
    }

    private func attachKeyboard(_ keyboard: GCKeyboard) {
        self.keyboard = keyboard
        keyboardConnected = true
        keyboard.keyboardInput?.keyChangedHandler = { [weak self] _, key, pressed in
            guard let usage = UIKeyboardHIDUsage(rawValue: key.rawValue) else { return }
            if pressed {
                self?.onKeyDown?(usage)
            } else {
                self?.onKeyUp?(usage)
            }
        }
    }
}
