// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import FoxCore

struct TouchInputMappingTests {
    @Test("Aspect-fit viewport maps touch points accurately into 0...32767")
    func mapsAspectFitCoordinates() {
        let outside = GuestTouchCoordinateSpace.touchscreen.mapPoint(
            GuestPoint(x: 50, y: 200),
            inBounds: GuestSize(width: 400, height: 400),
            contentSize: GuestSize(width: 200, height: 400),
            clampToViewport: false
        )
        #expect(outside == nil)

        let center = GuestTouchCoordinateSpace.touchscreen.mapPoint(
            GuestPoint(x: 200, y: 200),
            inBounds: GuestSize(width: 400, height: 400),
            contentSize: GuestSize(width: 200, height: 400),
            clampToViewport: false
        )
        #expect(center != nil)
        #expect(center?.x == 16384)
        #expect(center?.y == 16384)

        let bottomRight = GuestTouchCoordinateSpace.touchscreen.mapPoint(
            GuestPoint(x: 300, y: 400),
            inBounds: GuestSize(width: 400, height: 400),
            contentSize: GuestSize(width: 200, height: 400),
            clampToViewport: false
        )
        #expect(bottomRight?.x == 32767)
        #expect(bottomRight?.y == 32767)
    }

    @Test("Multi-touch slot allocator assigns up to 10 contacts and reuses freed slots")
    func multiTouchSlotLifecycle() {
        var allocator = GuestTouchSlotAllocator<Int>()
        let bounds = GuestSize(width: 390, height: 844)

        for id in 0..<10 {
            let ev = allocator.begin(id, at: GuestPoint(x: 100, y: 100), boundsSize: bounds, drawableSize: bounds, contentSize: bounds)
            #expect(ev?.slot == UInt32(id))
            #expect(ev?.pressed == true)
        }
        #expect(allocator.activeCount == 10)

        let overflow = allocator.begin(99, at: GuestPoint(x: 100, y: 100), boundsSize: bounds, drawableSize: bounds, contentSize: bounds)
        #expect(overflow == nil)

        let ended = allocator.end(3, at: GuestPoint(x: 120, y: 140), boundsSize: bounds, drawableSize: bounds, contentSize: bounds)
        #expect(ended?.slot == 3)
        #expect(ended?.pressed == false)

        let reused = allocator.begin(100, at: GuestPoint(x: 100, y: 100), boundsSize: bounds, drawableSize: bounds, contentSize: bounds)
        #expect(reused?.slot == 3)

        let cancelled = allocator.cancelAll()
        #expect(cancelled.count == 10)
        #expect(cancelled.allSatisfy { $0.cancelled && !$0.pressed })
        #expect(allocator.activeCount == 0)
    }
}
