// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// High-level lifecycle states of the Android virtual machine.
public enum VMLifecycleState: String, Equatable, Sendable {
    case stopped
    case booting
    case running
    case quiescing
    case hibernated
    case shuttingDown
    case failed

    public var label: String {
        switch self {
        case .stopped: "Stopped"
        case .booting: "Booting"
        case .running: "Running"
        case .quiescing: "Pausing"
        case .hibernated: "Hibernated"
        case .shuttingDown: "Shutting Down"
        case .failed: "Failed"
        }
    }

    public var isActive: Bool {
        switch self {
        case .booting, .running, .quiescing, .hibernated: true
        case .stopped, .shuttingDown, .failed: false
        }
    }
}

/// Host thermal severity mapped from iOS ProcessInfo.ThermalState.
public enum ThermalSeverity: String, Codable, Sendable, Comparable {
    case nominal
    case fair
    case serious
    case critical

    private var rank: Int {
        switch self {
        case .nominal: 0
        case .fair: 1
        case .serious: 2
        case .critical: 3
        }
    }

    public static func < (lhs: ThermalSeverity, rhs: ThermalSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// Snapshot of runtime CPU, RAM, GPU, and thermal telemetry.
public struct RuntimeTelemetry: Equatable, Sendable {
    public let cpuPercent: Int
    public let guestMemoryUsedMiB: UInt64
    public let guestMemoryAllocatedMiB: UInt64
    public let gpuMemoryUsedMiB: UInt64
    public let gpuMemoryBudgetMiB: UInt64
    public let framesPerSecond: Int
    public let thermalState: ThermalSeverity
    public let timestamp: Date

    public init(
        cpuPercent: Int = 0,
        guestMemoryUsedMiB: UInt64 = 0,
        guestMemoryAllocatedMiB: UInt64 = 0,
        gpuMemoryUsedMiB: UInt64 = 0,
        gpuMemoryBudgetMiB: UInt64 = 0,
        framesPerSecond: Int = 0,
        thermalState: ThermalSeverity = .nominal,
        timestamp: Date = Date()
    ) {
        self.cpuPercent = cpuPercent
        self.guestMemoryUsedMiB = guestMemoryUsedMiB
        self.guestMemoryAllocatedMiB = guestMemoryAllocatedMiB
        self.gpuMemoryUsedMiB = gpuMemoryUsedMiB
        self.gpuMemoryBudgetMiB = gpuMemoryBudgetMiB
        self.framesPerSecond = framesPerSecond
        self.thermalState = thermalState
        self.timestamp = timestamp
    }
}

/// Configuration passed when starting the Android guest.
public struct BootConfiguration: Equatable, Sendable {
    public var profile: PerformanceProfile
    public var guestMemoryMiB: UInt32
    public var vcpuCount: Int
    public var dataDiskCapacityGiB: Int
    public var useOptionalJitIfAttached: Bool
    public var engineMode: RuntimeEngineMode
    public var guestReleasePath: String?
    public var dataDiskPath: String?
    public var sessionRecordPath: String?
    public var timeZoneIdentifier: String?
    public var enableAOT: Bool

    public init(
        profile: PerformanceProfile = .ecoSustained,
        guestMemoryMiB: UInt32 = IPhone13Hardware.defaultGuestMemoryMiB,
        vcpuCount: Int = PerformanceProfile.ecoSustained.recommendedVcpuCount,
        dataDiskCapacityGiB: Int = 8,
        useOptionalJitIfAttached: Bool = false,
        engineMode: RuntimeEngineMode = .gadgets,
        guestReleasePath: String? = nil,
        dataDiskPath: String? = nil,
        sessionRecordPath: String? = nil,
        timeZoneIdentifier: String? = nil,
        enableAOT: Bool = true
    ) {
        self.profile = profile
        self.guestMemoryMiB = guestMemoryMiB
        self.vcpuCount = vcpuCount
        self.dataDiskCapacityGiB = dataDiskCapacityGiB
        self.useOptionalJitIfAttached = useOptionalJitIfAttached
        self.engineMode = engineMode
        self.guestReleasePath = guestReleasePath
        self.dataDiskPath = dataDiskPath
        self.sessionRecordPath = sessionRecordPath
        self.timeZoneIdentifier = timeZoneIdentifier
        self.enableAOT = enableAOT
    }
}

/// Read-only host capability and entitlement summary gathered on device.
public struct HostCapabilitiesReport: Equatable, Sendable {
    public let deviceModel: String
    public let osVersionString: String
    public let physicalMemoryMiB: UInt64
    public let jetsamLimitMiB: UInt64
    public let availableMemoryHeadroomMiB: UInt64
    public let metalDeviceName: String
    public let supportsMetal4: Bool
    public let supportsApple8Family: Bool
    public let supportsBCTextureCompression: Bool
    public let thermalState: ThermalSeverity

    public init(
        deviceModel: String,
        osVersionString: String,
        physicalMemoryMiB: UInt64,
        jetsamLimitMiB: UInt64,
        availableMemoryHeadroomMiB: UInt64,
        metalDeviceName: String,
        supportsMetal4: Bool,
        supportsApple8Family: Bool,
        supportsBCTextureCompression: Bool,
        thermalState: ThermalSeverity
    ) {
        self.deviceModel = deviceModel
        self.osVersionString = osVersionString
        self.physicalMemoryMiB = physicalMemoryMiB
        self.jetsamLimitMiB = jetsamLimitMiB
        self.availableMemoryHeadroomMiB = availableMemoryHeadroomMiB
        self.metalDeviceName = metalDeviceName
        self.supportsMetal4 = supportsMetal4
        self.supportsApple8Family = supportsApple8Family
        self.supportsBCTextureCompression = supportsBCTextureCompression
        self.thermalState = thermalState
    }
}

/// Engine-agnostic contract decoupling the SwiftUI interface from the virtualization runtime.
@MainActor
public protocol VMRuntimeControlling: AnyObject {
    var state: VMLifecycleState { get }
    var telemetry: RuntimeTelemetry { get }
    var statusMessage: String { get }
    var bootMilestone: BootMilestone { get }
    var bootCompletedCount: Int { get }
    var consoleLines: [String] { get }
    var isNativeRuntimeAvailable: Bool { get }
    var lastExitCode: Int32? { get }

    func start(configuration: BootConfiguration) async throws
    func shutdown() async throws
    func restart() async throws
    func quiesceForBackground() async
    func resumeFromBackground() async
    func updateThermalLimit(enabled: Bool)
}
