// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import FoxCore

struct MemoryBudgetTests {
    @Test("iPhone 13 1.5 GiB guest leaves healthy GPU budget at 4 and 6 vCPUs")
    func safeBudgetAt1536MiB() {
        let plan6 = MemoryBudgetCalculator.plan(
            processLimitMiB: IPhone13Hardware.nominalJetsamLimitMiB,
            guestMemoryMiB: 1536,
            vcpuCount: 6
        )
        #expect(!plan6.shortOfFloor)
        #expect(plan6.gadgetCacheBudgetMiB == 272)
        #expect(plan6.engineOverheadMiB == 617)
        #expect(plan6.gpuBudgetMiB == 501)

        let plan4 = MemoryBudgetCalculator.plan(
            processLimitMiB: IPhone13Hardware.nominalJetsamLimitMiB,
            guestMemoryMiB: 1536,
            vcpuCount: 4
        )
        #expect(!plan4.shortOfFloor)
        #expect(plan4.gadgetCacheBudgetMiB == 256)
        #expect(plan4.gpuBudgetMiB == 525)
    }

    @Test("iPhone 13 2.0 GiB guest triggers short-of-floor GPU starvation warning")
    func twoGiBGuestHitsFloor() {
        let plan = MemoryBudgetCalculator.plan(
            processLimitMiB: IPhone13Hardware.nominalJetsamLimitMiB,
            guestMemoryMiB: 2048,
            vcpuCount: 6
        )
        #expect(plan.shortOfFloor)
        #expect(plan.gpuBudgetMiB == MemoryBudgetCalculator.gpuBudgetFloorMiB)
    }
}
