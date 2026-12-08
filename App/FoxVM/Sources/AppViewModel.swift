// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import Foundation
import MetalKit
import Observation

/// Coordinates UI actions, guest image staging, and the active `VMRuntimeControlling`
/// implementation (`KernariumVMRuntime` on device builds, `MockVMRuntime` in Simulation).
@MainActor
@Observable
final class AppViewModel {
    var selectedProfile: PerformanceProfile = .balanced {
        didSet {
            configuration.profile = selectedProfile
            configuration.vcpuCount = selectedProfile.recommendedVcpuCount
            configuration.guestMemoryMiB = recommendedMemoryForCurrentHost()
            runtime.updateThermalLimit(enabled: selectedProfile.thermalFrameLimitEnabled)
        }
    }

    var configuration = BootConfiguration(
        profile: .balanced,
        guestMemoryMiB: IPhone13Hardware.defaultGuestMemoryMiB,
        vcpuCount: PerformanceProfile.balanced.recommendedVcpuCount
    )
    private(set) var hostReport: HostCapabilitiesReport
    private(set) var lastError: String?
    private(set) var isBusy = false

    let runtime: VMRuntimeControlling
    let releaseManager: GuestReleaseManager

    init(
        runtime: VMRuntimeControlling? = nil,
        hostReport: HostCapabilitiesReport? = nil,
        releaseManager: GuestReleaseManager? = nil
    ) {
        let resolvedHost = hostReport ?? HostDiagnosticsReader.capture()
        let resolvedRuntime: VMRuntimeControlling = if let runtime {
            runtime
        } else if FoxRuntimeBridge.isNativeFrameworkBundled() {
            KernariumVMRuntime()
        } else {
            MockVMRuntime()
        }

        self.runtime = resolvedRuntime
        self.hostReport = resolvedHost
        self.releaseManager = releaseManager ?? GuestReleaseManager()

        if resolvedHost.jetsamLimitMiB > 0, resolvedHost.jetsamLimitMiB < 2400 {
            self.configuration.guestMemoryMiB = IPhone13Hardware.recommendedGuestMemoryMiB(
                forJetsamLimitMiB: resolvedHost.jetsamLimitMiB,
                vcpuCount: self.configuration.vcpuCount
            )
        }
    }

    var state: VMLifecycleState { runtime.state }
    var telemetry: RuntimeTelemetry { runtime.telemetry }
    var statusMessage: String { runtime.statusMessage }
    var bootMilestone: BootMilestone { runtime.bootMilestone }
    var bootCompletedCount: Int { runtime.bootCompletedCount }
    var consoleLines: [String] { runtime.consoleLines }
    var isNativeRuntimeAvailable: Bool { runtime.isNativeRuntimeAvailable }
    var lastExitCode: Int32? { runtime.lastExitCode }
    var metalView: FoxGuestMetalView? { (runtime as? KernariumVMRuntime)?.metalView }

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
        if runtime.isNativeRuntimeAvailable, !releaseManager.state.isReady {
            lastError = "LineageOS 24 system image is not installed. Open Storage & Apps to download or import it."
            return
        }

        isBusy = true
        lastError = nil
        defer { isBusy = false }

        var bootConfig = configuration
        bootConfig.guestReleasePath = releaseManager.releaseDirectoryURL.path
        bootConfig.dataDiskPath = releaseManager.dataDiskURL.path
        bootConfig.sessionRecordPath = releaseManager.sessionRecordURL.path
        bootConfig.timeZoneIdentifier = TimeZone.current.identifier

        if runtime.isNativeRuntimeAvailable {
            guard DiskPath.isUsable(releaseManager.releaseDirectoryURL.path),
                  DiskPath.isUsable(releaseManager.dataDiskURL.path) else {
                lastError = "Guest storage path contains spaces or disallowed characters."
                return
            }
        }

        do {
            try await runtime.start(configuration: bootConfig)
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
            releaseManager.refreshState()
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

    func sendAndroidKey(_ key: AndroidHardwareKey) {
        (runtime as? KernariumVMRuntime)?.sendKey(key)
    }

    func holdAndroidPowerKey() {
        (runtime as? KernariumVMRuntime)?.holdPowerKey()
    }

    func handleSceneBackgrounded() async {
        await runtime.quiesceForBackground()
    }

    func handleSceneForegrounded() async {
        await runtime.resumeFromBackground()
        refreshHostDiagnostics()
        releaseManager.refreshState()
    }

    private func recommendedMemoryForCurrentHost() -> UInt32 {
        let limit = hostReport.jetsamLimitMiB
        if limit > 0, limit < 2400 {
            return IPhone13Hardware.recommendedGuestMemoryMiB(
                forJetsamLimitMiB: limit,
                vcpuCount: configuration.vcpuCount
            )
        }
        return selectedProfile.recommendedGuestMemoryMiB
    }
}
