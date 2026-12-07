// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import MetalKit
import SwiftUI
import UIKit

/// `MTKView` subclass hosting Android's Metal 4 surface, aspect-fit scaling,
/// Virtio-GPU scanout tracking, and 10-finger multitouch forwarding.
final class FoxGuestMetalView: MTKView {
    private var slotAllocator = GuestTouchSlotAllocator<ObjectIdentifier>()
    private var guestContentSize: GuestSize?

    var onTouchActivity: (@MainActor () -> Void)?

    override init(frame frameRect: CGRect, device: MTLDevice?) {
        super.init(frame: frameRect, device: device)
        configureView()
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        configureView()
    }

    private func configureView() {
        layer.contentsGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        isPaused = true
        enableSetNeedsDisplay = false
        autoResizeDrawable = false
        isMultipleTouchEnabled = true
        isUserInteractionEnabled = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateDrawableGeometry()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            cancelTrackedTouches()
        } else {
            updateDrawableGeometry()
        }
    }

    func updateDrawableGeometry() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.screen.nativeScale ?? max(1.0, contentScaleFactor)
        let pixelWidth = min(
            GuestTouchCoordinateSpace.maximumDisplayDimension,
            max(1, (Double(bounds.width) * Double(scale)).rounded(.down))
        )
        let pixelHeight = min(
            GuestTouchCoordinateSpace.maximumDisplayDimension,
            max(1, (Double(bounds.height) * Double(scale)).rounded(.down))
        )
        let targetSize = CGSize(width: pixelWidth, height: pixelHeight)
        if drawableSize != targetSize {
            drawableSize = targetSize
        }
    }

    @objc(umlSetGuestDisplayWidth:height:)
    func setGuestDisplay(width: UInt32, height: UInt32) {
        cancelTrackedTouches()
        guard width > 0, height > 0 else {
            guestContentSize = nil
            return
        }
        guestContentSize = GuestSize(width: Double(width), height: Double(height))
    }

    func cancelTrackedTouches() {
        dispatchTouchEvents(slotAllocator.cancelAll())
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        let boundsSize = GuestSize(width: Double(bounds.width), height: Double(bounds.height))
        let drawSize = currentDrawableGuestSize(fallback: boundsSize)
        for touch in touches {
            let pt = touch.location(in: self)
            if let event = slotAllocator.begin(
                ObjectIdentifier(touch),
                at: GuestPoint(x: Double(pt.x), y: Double(pt.y)),
                boundsSize: boundsSize,
                drawableSize: drawSize,
                contentSize: guestContentSize
            ) {
                dispatchTouchEvents([event])
            }
        }
        onTouchActivity?()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        let boundsSize = GuestSize(width: Double(bounds.width), height: Double(bounds.height))
        let drawSize = currentDrawableGuestSize(fallback: boundsSize)
        for touch in touches {
            let pt = touch.location(in: self)
            if let event = slotAllocator.move(
                ObjectIdentifier(touch),
                to: GuestPoint(x: Double(pt.x), y: Double(pt.y)),
                boundsSize: boundsSize,
                drawableSize: drawSize,
                contentSize: guestContentSize
            ) {
                dispatchTouchEvents([event])
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        let boundsSize = GuestSize(width: Double(bounds.width), height: Double(bounds.height))
        let drawSize = currentDrawableGuestSize(fallback: boundsSize)
        for touch in touches {
            let pt = touch.location(in: self)
            if let event = slotAllocator.end(
                ObjectIdentifier(touch),
                at: GuestPoint(x: Double(pt.x), y: Double(pt.y)),
                boundsSize: boundsSize,
                drawableSize: drawSize,
                contentSize: guestContentSize
            ) {
                dispatchTouchEvents([event])
            }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        for touch in touches {
            if let event = slotAllocator.cancel(ObjectIdentifier(touch)) {
                dispatchTouchEvents([event])
            }
        }
    }

    private func currentDrawableGuestSize(fallback: GuestSize) -> GuestSize {
        guard drawableSize.width > 0, drawableSize.height > 0 else {
            return fallback
        }
        return GuestSize(width: Double(drawableSize.width), height: Double(drawableSize.height))
    }

    private func dispatchTouchEvents(_ events: [GuestTouchSlotEvent]) {
        for event in events {
            if event.cancelled {
                FoxRuntimeBridge.cancelTouchSlot(event.slot)
            } else {
                FoxRuntimeBridge.sendTouchSlot(
                    event.slot,
                    x: event.x,
                    y: event.y,
                    pressed: event.pressed
                )
            }
        }
    }
}

/// SwiftUI wrapper hosting `FoxGuestMetalView` for inline preview or full-screen display.
struct GuestMetalSurfaceView: UIViewRepresentable {
    let metalView: FoxGuestMetalView

    func makeUIView(context: Context) -> FoxGuestMetalView {
        metalView
    }

    func updateUIView(_ uiView: FoxGuestMetalView, context: Context) {
        uiView.updateDrawableGeometry()
    }

    static func dismantleUIView(_ uiView: FoxGuestMetalView, coordinator: ()) {
        uiView.cancelTrackedTouches()
    }
}
