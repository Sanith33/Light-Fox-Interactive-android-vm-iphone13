// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Deterministic mock runtime used in iOS Simulator tests and when no native
/// `KRuntime_Android_6_18_4K.framework` is embedded.
@MainActor
public final class MockVMRuntime: VMRuntimeControlling {
    public private(set) var state: VMLifecycleState = .stopped
    public private(set) var telemetry = RuntimeTelemetry()
    public private(set) var statusMessage = "Ready (Simulation Mode)"
    public private(set) var bootMilestone: BootMilestone = .starting
    public private(set) var bootCompletedCount = 0
    public private(set) var consoleLines: [String] = []
    public let isNativeRuntimeAvailable = false
    public private(set) var lastExitCode: Int32?

    public private(set) var lastConfiguration: BootConfiguration?
    public private(set) var thermalLimitEnabled = true

    private let stepDelayNanoseconds: UInt64

    public init(stepDelayNanoseconds: UInt64 = 150_000_000) {
        self.stepDelayNanoseconds = stepDelayNanoseconds
    }

    public func start(configuration: BootConfiguration) async throws {
        guard !state.isActive else { return }
        lastConfiguration = configuration
        lastExitCode = nil
        state = .booting
        bootMilestone = .starting
        consoleLines = ["[mock] Booting UML 6.18 simulation..."]
        statusMessage = "Initializing UML 6.18 mock lifecycle..."
        if stepDelayNanoseconds > 0 {
            try await Task.sleep(nanoseconds: stepDelayNanoseconds)
        }
        bootMilestone = .ready
        bootCompletedCount += 1
        consoleLines.append("[mock] init: processing action (sys.boot_completed=1)")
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
        bootMilestone = .starting
        lastExitCode = 0
        telemetry = RuntimeTelemetry()
        consoleLines.append("[mock] reboot: Power down")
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
