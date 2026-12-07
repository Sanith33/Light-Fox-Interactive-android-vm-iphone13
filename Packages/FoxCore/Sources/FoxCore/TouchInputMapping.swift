// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Platform-independent 2D point for cross-platform FoxCore touch mapping tests.
public struct GuestPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Platform-independent 2D size for cross-platform FoxCore display & touch math.
public struct GuestSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// Platform-independent rectangle for aspect-fit viewport calculations.
public struct GuestRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// Standard Linux evdev keycodes (`<linux/input-event-codes.h>`) mapped by Android's `Generic.kl`.
public enum AndroidHardwareKey: UInt16, CaseIterable, Sendable {
    case volumeDown = 114
    case volumeUp = 115
    case power = 116
    case back = 158
    case home = 172

    public var label: String {
        switch self {
        case .volumeDown: "Volume Down"
        case .volumeUp: "Volume Up"
        case .power: "Power"
        case .back: "Back"
        case .home: "Home"
        }
    }
}

/// Maps UIKit view points onto Virtio touchscreen coordinates (`0...32767`).
public struct GuestTouchCoordinateSpace: Equatable, Sendable {
    public static let maximumTouchCoordinate: UInt32 = 32767
    public static let maximumDisplayDimension: Double = 4095
    public static let maximumTouchSlots = 10

    public static let touchscreen = GuestTouchCoordinateSpace(
        rangeWidth: Double(maximumTouchCoordinate) + 1,
        rangeHeight: Double(maximumTouchCoordinate) + 1
    )

    public let rangeWidth: Double
    public let rangeHeight: Double

    public init(rangeWidth: Double, rangeHeight: Double) {
        self.rangeWidth = rangeWidth
        self.rangeHeight = rangeHeight
    }

    public static func aspectFitViewport(contentSize: GuestSize, in containerSize: GuestSize) -> GuestRect? {
        guard contentSize.width.isFinite, contentSize.height.isFinite,
              containerSize.width.isFinite, containerSize.height.isFinite,
              contentSize.width > 0, contentSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return nil
        }
        let scale = min(containerSize.width / contentSize.width, containerSize.height / contentSize.height)
        let width = contentSize.width * scale
        let height = contentSize.height * scale
        return GuestRect(
            x: (containerSize.width - width) / 2,
            y: (containerSize.height - height) / 2,
            width: width,
            height: height
        )
    }

    public func mapPoint(
        _ point: GuestPoint,
        inBounds boundsSize: GuestSize,
        drawableSize: GuestSize? = nil,
        contentSize: GuestSize? = nil,
        clampToViewport: Bool = false
    ) -> (x: UInt32, y: UInt32)? {
        let effectiveDrawable = drawableSize ?? boundsSize
        let effectiveContent = contentSize ?? effectiveDrawable
        guard boundsSize.width > 0, boundsSize.height > 0,
              effectiveDrawable.width > 0, effectiveDrawable.height > 0,
              point.x.isFinite, point.y.isFinite,
              let viewport = Self.aspectFitViewport(contentSize: effectiveContent, in: effectiveDrawable) else {
            return nil
        }

        let drawablePoint = GuestPoint(
            x: point.x * effectiveDrawable.width / boundsSize.width,
            y: point.y * effectiveDrawable.height / boundsSize.height
        )
        if !clampToViewport {
            guard drawablePoint.x >= viewport.minX,
                  drawablePoint.x <= viewport.maxX,
                  drawablePoint.y >= viewport.minY,
                  drawablePoint.y <= viewport.maxY else {
                return nil
            }
        }

        let clampedX = min(max(drawablePoint.x, viewport.minX), viewport.maxX)
        let clampedY = min(max(drawablePoint.y, viewport.minY), viewport.maxY)
        let mappedX = min(
            max(((clampedX - viewport.minX) * rangeWidth / viewport.width).rounded(.down), 0),
            rangeWidth - 1
        )
        let mappedY = min(
            max(((clampedY - viewport.minY) * rangeHeight / viewport.height).rounded(.down), 0),
            rangeHeight - 1
        )
        return (UInt32(mappedX), UInt32(mappedY))
    }
}

/// Event emitted for a single Virtio multitouch contact slot (`0..<10`).
public struct GuestTouchSlotEvent: Equatable, Sendable {
    public let slot: UInt32
    public let x: UInt32
    public let y: UInt32
    public let pressed: Bool
    public let cancelled: Bool

    public init(slot: UInt32, x: UInt32, y: UInt32, pressed: Bool, cancelled: Bool = false) {
        self.slot = slot
        self.x = x
        self.y = y
        self.pressed = pressed
        self.cancelled = cancelled
    }
}

/// Assigns stable slot indices (`0..<10`) to active UIKit finger identities.
public struct GuestTouchSlotAllocator<ID: Hashable>: Sendable where ID: Sendable {
    private struct ActiveContact: Sendable {
        let slot: UInt32
        var lastX: UInt32
        var lastY: UInt32
    }

    private var activeByID: [ID: ActiveContact] = [:]
    private var usedSlots = Set<UInt32>()

    public init() {}

    public var activeCount: Int { activeByID.count }

    public mutating func begin(
        _ id: ID,
        at point: GuestPoint,
        boundsSize: GuestSize,
        drawableSize: GuestSize?,
        contentSize: GuestSize?
    ) -> GuestTouchSlotEvent? {
        guard activeByID[id] == nil else {
            return move(id, to: point, boundsSize: boundsSize, drawableSize: drawableSize, contentSize: contentSize)
        }
        guard let coords = GuestTouchCoordinateSpace.touchscreen.mapPoint(
            point,
            inBounds: boundsSize,
            drawableSize: drawableSize,
            contentSize: contentSize,
            clampToViewport: false
        ) else {
            return nil
        }
        guard let slot = (0..<UInt32(GuestTouchCoordinateSpace.maximumTouchSlots)).first(where: { !usedSlots.contains($0) }) else {
            return nil
        }
        usedSlots.insert(slot)
        activeByID[id] = ActiveContact(slot: slot, lastX: coords.x, lastY: coords.y)
        return GuestTouchSlotEvent(slot: slot, x: coords.x, y: coords.y, pressed: true)
    }

    public mutating func move(
        _ id: ID,
        to point: GuestPoint,
        boundsSize: GuestSize,
        drawableSize: GuestSize?,
        contentSize: GuestSize?
    ) -> GuestTouchSlotEvent? {
        guard var contact = activeByID[id],
              let coords = GuestTouchCoordinateSpace.touchscreen.mapPoint(
                  point,
                  inBounds: boundsSize,
                  drawableSize: drawableSize,
                  contentSize: contentSize,
                  clampToViewport: true
              ) else {
            return nil
        }
        contact.lastX = coords.x
        contact.lastY = coords.y
        activeByID[id] = contact
        return GuestTouchSlotEvent(slot: contact.slot, x: coords.x, y: coords.y, pressed: true)
    }

    public mutating func end(
        _ id: ID,
        at point: GuestPoint,
        boundsSize: GuestSize,
        drawableSize: GuestSize?,
        contentSize: GuestSize?
    ) -> GuestTouchSlotEvent? {
        guard let contact = activeByID.removeValue(forKey: id) else { return nil }
        usedSlots.remove(contact.slot)
        let coords = GuestTouchCoordinateSpace.touchscreen.mapPoint(
            point,
            inBounds: boundsSize,
            drawableSize: drawableSize,
            contentSize: contentSize,
            clampToViewport: true
        ) ?? (contact.lastX, contact.lastY)
        return GuestTouchSlotEvent(slot: contact.slot, x: coords.x, y: coords.y, pressed: false)
    }

    public mutating func cancel(_ id: ID) -> GuestTouchSlotEvent? {
        guard let contact = activeByID.removeValue(forKey: id) else { return nil }
        usedSlots.remove(contact.slot)
        return GuestTouchSlotEvent(
            slot: contact.slot,
            x: contact.lastX,
            y: contact.lastY,
            pressed: false,
            cancelled: true
        )
    }

    public mutating func cancelAll() -> [GuestTouchSlotEvent] {
        let sorted = activeByID.values.sorted { $0.slot < $1.slot }
        activeByID.removeAll()
        usedSlots.removeAll()
        return sorted.map {
            GuestTouchSlotEvent(slot: $0.slot, x: $0.lastX, y: $0.lastY, pressed: false, cancelled: true)
        }
    }
}
