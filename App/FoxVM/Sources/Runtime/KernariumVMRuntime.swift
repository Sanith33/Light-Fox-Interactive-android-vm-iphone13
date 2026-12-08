// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import Foundation
import Metal
import MetalKit
import Observation
import UIKit

enum FoxRuntimeError: LocalizedError {
    case nativeFrameworkMissing
    case guestBundleMissing
    case bridgeLoadFailed(String)
    case runtimeExitedWithError(Int32)

    var errorDescription: String? {
        switch self {
        case .nativeFrameworkMissing:
            "KRuntime_Android_6_18_4K.framework is not embedded in this build."
        case .guestBundleMissing:
            "LineageOS 24 system image is not installed. Download or import it in Storage & Apps."
        case .bridgeLoadFailed(let detail):
            "Failed to initialize Kernarium runtime: \(detail)"
        case .runtimeExitedWithError(let code):
            "Android VM exited with runtime error code \(code)."
        }
    }
}

/// Live `VMRuntimeControlling` implementation backed by `FoxRuntimeBridge`
/// (`KRuntime_Android_6_18_4K.framework`) on device, keeping a dedicated OS thread
/// for the blocking `kernarium_runtime_api::run` loop.
@MainActor
@Observable
final class KernariumVMRuntime: VMRuntimeControlling {
    private static let maxConsoleLines = 300

    private(set) var state: VMLifecycleState = .stopped
    private(set) var telemetry = RuntimeTelemetry()
    private(set) var statusMessage: String
    private(set) var bootMilestone: BootMilestone = .starting
    private(set) var bootCompletedCount = 0
    private(set) var consoleLines: [String] = []
    private(set) var lastExitCode: Int32?

    let isNativeRuntimeAvailable: Bool
    let metalView: FoxGuestMetalView

    private var scanner = ConsoleBootScanner()
    private var lastConfiguration: BootConfiguration?
    private var stopContinuations: [CheckedContinuation<Void, Never>] = []
    private var telemetryTask: Task<Void, Never>?
    private var previousTimestampNs: UInt64 = 0
    private var previousProcessorTimeNs: UInt64 = 0
    private var previousPresentedFrames: UInt64 = 0
    private var thermalLimitEnabled = true

    init() {
        let device = MTLCreateSystemDefaultDevice()
        let view = FoxGuestMetalView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), device: device)
        self.metalView = view

        let bundled = FoxRuntimeBridge.isNativeFrameworkBundled()
        self.isNativeRuntimeAvailable = bundled
        if bundled, let name = FoxRuntimeBridge.bundledFrameworkName() {
            self.statusMessage = "Ready (\(name))"
        } else {
            self.statusMessage = "Simulation Fallback (Device runtime not bundled)"
        }
    }

    func start(configuration: BootConfiguration) async throws {
        guard !state.isActive else { return }
        guard isNativeRuntimeAvailable else {
            throw FoxRuntimeError.nativeFrameworkMissing
        }
        guard let releasePath = configuration.guestReleasePath,
              let dataDiskPath = configuration.dataDiskPath,
              FileManager.default.fileExists(atPath: releasePath) else {
            throw FoxRuntimeError.guestBundleMissing
        }

        do {
            try FoxRuntimeBridge.selectAndroidRuntime()
        } catch {
            throw FoxRuntimeError.bridgeLoadFailed(error.localizedDescription)
        }

        lastConfiguration = configuration
        lastExitCode = nil
        scanner.beginNewBoot()
        bootMilestone = .starting
        consoleLines.removeAll(keepingCapacity: true)
        previousTimestampNs = 0
        previousProcessorTimeNs = 0
        previousPresentedFrames = 0

        state = .booting
        statusMessage = "Booting Linux 6.18 & LineageOS 24..."

        FoxRuntimeBridge.setConsoleOutputHandler { [weak self] data in
            Task { @MainActor [weak self] in
                self?.handleConsoleData(data)
            }
        }
        FoxRuntimeBridge.setRestartHandler { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.handleGuestRestart()
            }
        }

        let bootConfig = makeBootConfig(
            configuration: configuration,
            releasePath: releasePath,
            dataDiskPath: dataDiskPath
        )
        let view = metalView

        startTelemetryLoop(allocatedMemoryMiB: UInt64(configuration.guestMemoryMiB))

        FoxRuntimeBridge.startAndroidAsync(withMetalView: view, config: bootConfig) { [weak self] exitCode in
            Task { @MainActor [weak self] in
                self?.handleRuntimeExited(code: exitCode)
            }
        }
    }

    func shutdown() async throws {
        guard state.isActive else { return }
        state = .shuttingDown
        statusMessage = "Stopping Android guest and flushing disks..."
        _ = FoxRuntimeBridge.syncGuest()
        FoxRuntimeBridge.requestStop()
        await waitForRuntimeStop()
    }

    func restart() async throws {
        guard state.isActive else { return }
        let config = lastConfiguration ?? BootConfiguration()
        try await shutdown()
        try await start(configuration: config)
    }

    func quiesceForBackground() async {
        guard state == .running || state == .booting else { return }
        metalView.cancelTrackedTouches()
        _ = FoxRuntimeBridge.holdGPU(whenIdleQuietMs: 80, limitMs: 1200)
        _ = FoxRuntimeBridge.setBackgroundThrottle(true)
        _ = FoxRuntimeBridge.quiesceResident()
        _ = FoxRuntimeBridge.syncGuest()
        state = .hibernated
        statusMessage = "Quiesced guest & gated GPU for background"
    }

    func resumeFromBackground() async {
        guard state == .hibernated else { return }
        FoxRuntimeBridge.resume()
        _ = FoxRuntimeBridge.setBackgroundThrottle(false)
        _ = FoxRuntimeBridge.setGPUHold(0)
        state = bootMilestone == .ready ? .running : .booting
        statusMessage = bootMilestone == .ready
            ? "LineageOS 24 active (sys.boot_completed=1)"
            : "Resumed Android boot (\(bootMilestone.label))"
    }

    func sendKey(_ key: AndroidHardwareKey) {
        guard state.isActive else { return }
        FoxRuntimeBridge.sendKeyCode(key.rawValue, pressed: true)
        FoxRuntimeBridge.sendKeyCode(key.rawValue, pressed: false)
    }

    func holdPowerKey(seconds: Double = 0.8) {
        guard state.isActive else { return }
        FoxRuntimeBridge.sendKeyCode(AndroidHardwareKey.power.rawValue, pressed: true)
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            FoxRuntimeBridge.sendKeyCode(AndroidHardwareKey.power.rawValue, pressed: false)
        }
    }

    func updateThermalLimit(enabled: Bool) {
        thermalLimitEnabled = enabled
    }

    private func makeBootConfig(
        configuration: BootConfiguration,
        releasePath: String,
        dataDiskPath: String
    ) -> FoxRuntimeBootConfig {
        let bounds = metalView.bounds.size
        let scale = metalView.window?.screen.nativeScale ?? max(1.0, metalView.contentScaleFactor)
        let pixelWidth = max(720, min(4095, UInt32((bounds.width > 0 ? bounds.width : 390) * scale)))
        let pixelHeight = max(1280, min(4095, UInt32((bounds.height > 0 ? bounds.height : 844) * scale)))

        let config = FoxRuntimeBootConfig()
        config.width = pixelWidth
        config.height = pixelHeight
        config.dotsPerInch = UInt32(160 * max(1, Int(scale.rounded())))
        config.guestMemoryMiB = configuration.guestMemoryMiB
        config.guestProcessorCount = UInt32(configuration.vcpuCount)
        config.androidDataGiB = UInt32(max(4, configuration.dataDiskCapacityGiB))
        config.engineMode = configuration.engineMode.cStatement
        config.disableAOT = !configuration.enableAOT
        config.gpuBudgetApplicationMiB = UInt32(MemoryBudgetCalculator.applicationCeilingMiB)
        config.gpuBudgetEngineMiB = UInt32(MemoryBudgetCalculator.engineRestMiB)
        config.gpuBudgetHeadroomMiB = UInt32(MemoryBudgetCalculator.safetyHeadroomMiB)
        config.releaseDirectoryPath = releasePath
        config.dataDiskPath = dataDiskPath
        config.sessionRecordPath = configuration.sessionRecordPath
        config.timeZoneIdentifier = configuration.timeZoneIdentifier ?? TimeZone.current.identifier
        return config
    }

    private func handleConsoleData(_ data: Data) {
        let events = scanner.feed(data)
        for event in events {
            appendConsoleLine(event.line)
            if let milestone = event.milestone {
                if milestone > bootMilestone {
                    bootMilestone = milestone
                }
                if state == .booting {
                    statusMessage = "Booting: \(milestone.label)..."
                }
            }
            if event.bootCompleted {
                bootCompletedCount = scanner.bootCompletedCount
                state = .running
                statusMessage = "LineageOS 24 booted (sys.boot_completed=1)"
            } else if event.recoveryStarted {
                state = .running
                statusMessage = "Android Recovery active"
            }
        }
    }

    private func appendConsoleLine(_ line: String) {
        consoleLines.append(line)
        if consoleLines.count > Self.maxConsoleLines {
            consoleLines.removeFirst(consoleLines.count - Self.maxConsoleLines)
        }
    }

    private func handleGuestRestart() {
        scanner.beginNewBoot()
        bootMilestone = .starting
        state = .booting
        statusMessage = "Android guest restarting..."
    }

    private func handleRuntimeExited(code: Int32) {
        telemetryTask?.cancel()
        telemetryTask = nil
        FoxRuntimeBridge.setConsoleOutputHandler(nil)
        FoxRuntimeBridge.setRestartHandler(nil)

        lastExitCode = code
        telemetry = RuntimeTelemetry()

        let waitingStops = stopContinuations
        stopContinuations.removeAll()
        for continuation in waitingStops {
            continuation.resume()
        }

        if state == .shuttingDown || code == 0 {
            state = .stopped
            bootMilestone = .starting
            statusMessage = "Stopped cleanly"
        } else {
            state = .failed
            if let diagnostic = consoleLines.last(where: { $0.contains("Kernarium:") }) {
                statusMessage = "\(diagnostic) (exit \(code))"
            } else {
                statusMessage = "Runtime stopped with exit code \(code)"
            }
        }
    }

    private func waitForRuntimeStop() async {
        guard state.isActive || state == .shuttingDown else { return }
        await withCheckedContinuation { continuation in
            stopContinuations.append(continuation)
        }
    }

    private func startTelemetryLoop(allocatedMemoryMiB: UInt64) {
        telemetryTask?.cancel()
        telemetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { break }
                self?.refreshStatistics(allocatedMemoryMiB: allocatedMemoryMiB)
            }
        }
    }

    private func refreshStatistics(allocatedMemoryMiB: UInt64) {
        guard let stats = FoxRuntimeBridge.readStatistics() else { return }

        var cpuPercent = telemetry.cpuPercent
        if previousTimestampNs > 0, stats.timestampNs > previousTimestampNs, stats.processorCount > 0 {
            let dt = stats.timestampNs - previousTimestampNs
            let dCpu = stats.processorTimeNs >= previousProcessorTimeNs
                ? (stats.processorTimeNs - previousProcessorTimeNs)
                : 0
            let raw = Double(dCpu) / (Double(dt) * Double(stats.processorCount)) * 100.0
            cpuPercent = max(0, min(100, Int(raw.rounded())))
        }
        let fps = previousTimestampNs > 0 && stats.presentedFrames >= previousPresentedFrames
            ? Int(stats.presentedFrames - previousPresentedFrames)
            : Int(stats.displayRefreshHz)

        previousTimestampNs = stats.timestampNs
        previousProcessorTimeNs = stats.processorTimeNs
        previousPresentedFrames = stats.presentedFrames

        telemetry = RuntimeTelemetry(
            cpuPercent: cpuPercent,
            guestMemoryUsedMiB: stats.memoryBytes / (1024 * 1024),
            guestMemoryAllocatedMiB: allocatedMemoryMiB,
            gpuMemoryUsedMiB: stats.gpuMemoryUsedBytes / (1024 * 1024),
            gpuMemoryBudgetMiB: stats.gpuMemoryBudgetBytes / (1024 * 1024),
            framesPerSecond: fps,
            thermalState: HostDiagnosticsReader.mapThermalState(ProcessInfo.processInfo.thermalState)
        )
    }
}
