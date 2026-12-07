// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Deterministic mock runtime used in Milestone 0 for UI validation and unit tests
/// prior to embedding `KRuntime_Android_6_18_4K.xcframework` in Milestone 1.
@MainActor
public final class MockVMRuntime: VMRuntimeControlling {
    public private(set) var state: VMLifecycleState = .stopped
    public private(set) var telemetry = RuntimeTelemetry()
    public private(set) var statusMessage = "Ready (M0 Simulation — Runtime linked in M1)"
    public private(set) var lastConfiguration: BootConfiguration?
    public private(set) var thermalLimitEnabled = true

    private let stepDelayNanoseconds: UInt64

    public init(stepDelayNanoseconds: UInt64 = 150_000_000) {
        self.stepDelayNanoseconds = stepDelayNanoseconds
    }

    public func start(configuration: BootConfiguration) async throws {
        guard !state.isActive else { return }
        lastConfiguration = configuration
        state = .booting
        statusMessage = "Initializing UML 6.18 mock lifecycle..."
        if stepDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: stepDelayNanoseconds)
        }
        let budget = MemoryBudgetCalculator.plan(
            processLimitMiB: IPhone13Hardware.nominalJetsamLimitMiB,
            guestMemoryMiB: configuration.guestMemoryMiB,
            vcpuCount: configuration.vcpuCount
        )
        state = .running
        telemetry = RuntimeTelemetry(
            cpuPercent: 18,
            guestMemoryUsedMiB: 740,
            guestMemoryAllocatedMiB: UInt64(configuration.guestMemoryMiB),
            gpuMemoryUsedMiB: 128,
            gpuMemoryBudgetMiB: budget.gpuBudgetMiB,
            framesPerSecond: 60,
            thermalState: .nominal
        )
        statusMessage = "Mock guest online (\(configuration.profile.displayName))"
    }

    public func shutdown() async throws {
        guard state.isActive else { return }
        state = .shuttingDown
        statusMessage = "Syncing virtual disks and shutting down..."
        if stepDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: stepDelayNanoseconds)
        }
        state = .stopped
        telemetry = RuntimeTelemetry()
        statusMessage = "Stopped cleanly"
    }

    public func restart() async throws {
        guard state.isActive else { return }
        let config = lastConfiguration ?? BootConfiguration()
        try await shutdown()
        try await start(configuration: config)
    }

    public func quiesceForBackground() async {
        guard state == .running else { return }
        state = .hibernated
        statusMessage = "Hibernated guest RAM to temporary storage"
    }

    public func resumeFromBackground() async {
        guard state == .hibernated else { return }
        state = .running
        statusMessage = "Restored guest from hibernation"
    }

    public func updateThermalLimit(enabled: Bool) {
        thermalLimitEnabled = enabled
    }
}
