// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import Foundation
import Observation

/// Coordinates UI actions with the injected `VMRuntimeControlling` implementation
/// and refreshes host hardware diagnostics.
@MainActor
@Observable
final class AppViewModel {
    var selectedProfile: PerformanceProfile = .ecoSustained {
        didSet {
            configuration.profile = selectedProfile
            configuration.vcpuCount = selectedProfile.recommendedVcpuCount
            configuration.guestMemoryMiB = selectedProfile.recommendedGuestMemoryMiB
            runtime.updateThermalLimit(enabled: selectedProfile.thermalFrameLimitEnabled)
        }
    }

    var configuration = BootConfiguration()
    private(set) var hostReport: HostCapabilitiesReport
    private(set) var lastError: String?
    private(set) var isBusy = false

    let runtime: VMRuntimeControlling

    init(
        runtime: VMRuntimeControlling = MockVMRuntime(),
        hostReport: HostCapabilitiesReport? = nil
    ) {
        self.runtime = runtime
        self.hostReport = hostReport ?? HostDiagnosticsReader.capture()
    }

    var state: VMLifecycleState { runtime.state }
    var telemetry: RuntimeTelemetry { runtime.telemetry }
    var statusMessage: String { runtime.statusMessage }

    var activeMemoryPlan: MemoryBudgetPlan {
        let limitMiB = hostReport.jetsamLimitMiB > 0
            ? hostReport.jetsamLimitMiB
            : IPhone13Hardware.nominalJetsamLimitMiB
        return MemoryBudgetCalculator.plan(
            processLimitMiB: limitMiB,
            guestMemoryMiB: configuration.guestMemoryMiB,
            vcpuCount: configuration.vcpuCount
        )
    }

    func refreshHostDiagnostics() {
        hostReport = HostDiagnosticsReader.capture()
    }

    func startVM() async {
        guard !isBusy, !state.isActive else { return }
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        do {
            try await runtime.start(configuration: configuration)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func shutdownVM() async {
        guard !isBusy, state.isActive else { return }
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        do {
            try await runtime.shutdown()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func restartVM() async {
        guard !isBusy, state.isActive else { return }
        isBusy = true
        lastError = nil
        defer { isBusy = false }
        do {
            try await runtime.restart()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func handleSceneBackgrounded() async {
        await runtime.quiesceForBackground()
    }

    func handleSceneForegrounded() async {
        await runtime.resumeFromBackground()
        refreshHostDiagnostics()
    }
}
