// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import Testing
@testable import FoxCore

struct ConsoleBootScannerTests {
    @Test("Scanner detects Linux kernel, Android init, SurfaceFlinger, and sys.boot_completed across split chunks")
    func detectsMilestonesAcrossSplitChunks() {
        var scanner = ConsoleBootScanner()
        #expect(scanner.currentMilestone == .starting)
        #expect(scanner.bootCompletedCount == 0)

        let events1 = scanner.feed("[    0.000000] Linux version 6.18.60-android17\r\n")
        #expect(events1.count == 1)
        #expect(events1[0].milestone == .kernelRunning)
        #expect(scanner.currentMilestone == .kernelRunning)

        let events2 = scanner.feed("init: init first ")
        #expect(events2.isEmpty)
        let events3 = scanner.feed("stage started!\ninit: starting service 'surfaceflinger'...\n")
        #expect(events3.map(\.milestone) == [.androidStarting, .screenStarting])
        #expect(scanner.currentMilestone == .screenStarting)

        let events4 = scanner.feed("init: processing action (sys.boot_completed=1)\n")
        #expect(events4.count == 1)
        #expect(events4[0].milestone == .ready)
        #expect(events4[0].bootCompleted)
        #expect(scanner.bootCompletedCount == 1)

        // Duplicate completion marker in the same boot does not increment count twice.
        let events5 = scanner.feed("apexd: BootCompleted\n")
        #expect(events5.count == 1)
        #expect(!events5[0].bootCompleted)
        #expect(scanner.bootCompletedCount == 1)

        scanner.beginNewBoot()
        #expect(scanner.currentMilestone == .starting)
        let events6 = scanner.feed("init: processing action (sys.boot_completed=1)\n")
        #expect(events6[0].bootCompleted)
        #expect(scanner.bootCompletedCount == 2)
    }

    @Test("Recommended guest memory respects free-sideloaded 2098 MiB Jetsam limit")
    func recommendedMemoryAdaptsToMeasuredLimit() {
        let sideloadPreset = IPhone13Hardware.recommendedGuestMemoryMiB(
            forJetsamLimitMiB: 2098,
            vcpuCount: 4
        )
        let sideloadPlan = MemoryBudgetCalculator.plan(
            processLimitMiB: 2098,
            guestMemoryMiB: sideloadPreset,
            vcpuCount: 4
        )
        #expect(sideloadPreset == 896)
        #expect(!sideloadPlan.shortOfFloor)

        let entitledPreset = IPhone13Hardware.recommendedGuestMemoryMiB(
            forJetsamLimitMiB: 2867,
            vcpuCount: 6
        )
        #expect(entitledPreset == 1536)
    }

    @Test("DiskPath rejects Application Support spaces and accepts Library/FoxVM")
    func diskPathRejectsSpaces() {
        #expect(!DiskPath.isUsable("/var/mobile/Library/Application Support/FoxVM/data.img"))
        #expect(DiskPath.isUsable("/var/mobile/Library/FoxVM/instances/default/data.img"))
    }
}
