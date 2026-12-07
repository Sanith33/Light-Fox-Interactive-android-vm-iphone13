// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import FoxCore

struct ProfileTests {
    @Test("All performance profiles respect iPhone 13 default guest RAM")
    func profilesRespectSafeGuestRam() {
        for profile in PerformanceProfile.allCases {
            #expect(profile.recommendedGuestMemoryMiB == 1536)
            #expect(profile.recommendedVcpuCount >= 4)
            #expect(profile.recommendedVcpuCount <= IPhone13Hardware.physicalCpuCores)
        }
    }

    @Test("MockVMRuntime transitions cleanly through start, hibernate, resume, and shutdown")
    @MainActor
    func mockLifecycleTransitions() async throws {
        let runtime = MockVMRuntime(stepDelayNanoseconds: 0)
        #expect(runtime.state == .stopped)

        try await runtime.start(configuration: BootConfiguration())
        #expect(runtime.state == .running)
        #expect(runtime.telemetry.gpuMemoryBudgetMiB == 525)

        await runtime.quiesceForBackground()
        #expect(runtime.state == .hibernated)

        await runtime.resumeFromBackground()
        #expect(runtime.state == .running)

        try await runtime.shutdown()
        #expect(runtime.state == .stopped)
    }
}
