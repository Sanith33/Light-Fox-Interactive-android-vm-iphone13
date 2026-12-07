// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Hardware constants for the target Apple iPhone 13 (A15 Bionic, 4 GB RAM).
public enum IPhone13Hardware {
    public static let deviceModelName = "Apple iPhone 13"
    public static let socName = "Apple A15 Bionic"
    public static let physicalCpuCores = 6
    public static let performanceCores = 2
    public static let efficiencyCores = 4
    public static let gpuCores = 4
    public static let physicalRamBytes: UInt64 = 4 * 1024 * 1024 * 1024

    /// Measured Jetsam footprint ceiling on 4 GB A15 iOS hardware (~2,867 MiB)
    /// derived from Kernarium's os_memory_limit observations.
    public static let nominalJetsamLimitMiB: UInt64 = 2867

    /// Recommended safe guest RAM ceiling (1.5 GiB) leaving adequate GPU budget
    /// when `increased-memory-limit` is active (~2,867 MiB Jetsam ceiling).
    public static let defaultGuestMemoryMiB: UInt32 = 1536

    /// Selectable guest RAM presets (in MiB), from free-sideloaded safe sizes up to 1.5 GiB.
    public static let guestMemoryPresetsMiB: [UInt32] = [768, 896, 1024, 1152, 1280, 1536]

    /// Picks the largest preset that avoids GPU floor starvation under the measured Jetsam limit.
    public static func recommendedGuestMemoryMiB(forJetsamLimitMiB limitMiB: UInt64, vcpuCount: Int) -> UInt32 {
        let candidates = guestMemoryPresetsMiB.reversed()
        for preset in candidates {
            let plan = MemoryBudgetCalculator.plan(
                processLimitMiB: limitMiB,
                guestMemoryMiB: preset,
                vcpuCount: vcpuCount
            )
            if !plan.shortOfFloor {
                return preset
            }
        }
        return guestMemoryPresetsMiB[0]
    }
}

/// Configurable performance profiles tuned for the iPhone 13 thermal and RAM envelope.
public enum PerformanceProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case ecoSustained
    case balanced
    case legacyGaming

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ecoSustained: "Eco / Sustained"
        case .balanced: "Balanced"
        case .legacyGaming: "Legacy Gaming"
        }
    }

    public var summary: String {
        switch self {
        case .ecoSustained:
            "4 vCPUs, 720p render scale, 60 Hz thermal cap. Best battery and sustained thermals."
        case .balanced:
            "6 vCPUs, native aspect scale, 60 Hz with automatic thermal throttling."
        case .legacyGaming:
            "6 vCPUs, 720p render scale for maximum GPU headroom, controller & OldApp ready."
        }
    }

    public var recommendedVcpuCount: Int {
        switch self {
        case .ecoSustained: 4
        case .balanced, .legacyGaming: 6
        }
    }

    public var recommendedGuestMemoryMiB: UInt32 {
        IPhone13Hardware.defaultGuestMemoryMiB
    }

    public var renderScalePercent: Int {
        switch self {
        case .ecoSustained, .legacyGaming: 70
        case .balanced: 100
        }
    }

    public var thermalFrameLimitEnabled: Bool {
        switch self {
        case .ecoSustained, .balanced: true
        case .legacyGaming: true
        }
    }
}

/// Result of computing the unified iOS Jetsam and Metal GPU memory budget.
public struct MemoryBudgetPlan: Equatable, Sendable {
    public let processLimitMiB: UInt64
    public let guestMemoryMiB: UInt32
    public let gadgetCacheBudgetMiB: UInt64
    public let engineOverheadMiB: UInt64
    public let gpuBudgetMiB: UInt64
    public let shortOfFloor: Bool

    public init(
        processLimitMiB: UInt64,
        guestMemoryMiB: UInt32,
        gadgetCacheBudgetMiB: UInt64,
        engineOverheadMiB: UInt64,
        gpuBudgetMiB: UInt64,
        shortOfFloor: Bool
    ) {
        self.processLimitMiB = processLimitMiB
        self.guestMemoryMiB = guestMemoryMiB
        self.gadgetCacheBudgetMiB = gadgetCacheBudgetMiB
        self.engineOverheadMiB = engineOverheadMiB
        self.gpuBudgetMiB = gpuBudgetMiB
        self.shortOfFloor = shortOfFloor
    }
}

/// Computes safe guest RAM and host Metal GPU budgets matching Kernarium's
/// `guest_memory_budget.hpp` and `gpu_budget.hpp` contracts.
public enum MemoryBudgetCalculator {
    public static let gpuBudgetFloorMiB: UInt64 = 352
    public static let applicationCeilingMiB: UInt64 = 64
    public static let engineRestMiB: UInt64 = 320
    public static let safetyHeadroomMiB: UInt64 = 45 + 40 + 64
    public static let minimumCacheBudgetMiB: UInt64 = 128

    /// Per-vCPU gadget cache cap in MiB for 1..8 vCPUs (`gadget_cache_cap_mib`).
    private static let cacheCapByVcpuMiB: [UInt64] = [160, 192, 224, 256, 272, 272, 304, 304]

    /// Per-vCPU cache burst excess in MiB for 1..8 vCPUs (`gadget_cache_burst_mib`).
    private static let cacheBurstByVcpuMiB: [UInt64] = [1, 1, 1, 1, 1, 1, 1, 2]

    public static func gadgetCacheCapMiB(vcpuCount: Int) -> UInt64 {
        let clamped = max(1, vcpuCount)
        if clamped <= cacheCapByVcpuMiB.count {
            return cacheCapByVcpuMiB[clamped - 1]
        }
        return cacheCapByVcpuMiB[cacheCapByVcpuMiB.count - 1] + UInt64(clamped - cacheCapByVcpuMiB.count) * 16
    }

    public static func gadgetCacheBudgetMiB(
        guestMemoryMiB: UInt32,
        processLimitMiB: UInt64,
        vcpuCount: Int
    ) -> UInt64 {
        var budget = max(minimumCacheBudgetMiB, UInt64(guestMemoryMiB) / 4)
        if processLimitMiB > 0 {
            let limitShare = max(processLimitMiB / 8, 16)
            budget = min(budget, limitShare, gadgetCacheCapMiB(vcpuCount: vcpuCount))
        }
        return budget
    }

    public static func plan(
        processLimitMiB: UInt64,
        guestMemoryMiB: UInt32,
        vcpuCount: Int
    ) -> MemoryBudgetPlan {
        let clampedVcpu = max(1, vcpuCount)
        let cacheBudget = gadgetCacheBudgetMiB(
            guestMemoryMiB: guestMemoryMiB,
            processLimitMiB: processLimitMiB,
            vcpuCount: clampedVcpu
        )
        let burst = cacheBurstByVcpuMiB[min(clampedVcpu, cacheBurstByVcpuMiB.count) - 1]
        let slotTags = UInt64(clampedVcpu) * 4
        let engine = cacheBudget + burst + slotTags + engineRestMiB

        guard processLimitMiB > 0 else {
            return MemoryBudgetPlan(
                processLimitMiB: 0,
                guestMemoryMiB: guestMemoryMiB,
                gadgetCacheBudgetMiB: cacheBudget,
                engineOverheadMiB: engine,
                gpuBudgetMiB: UInt64(guestMemoryMiB),
                shortOfFloor: false
            )
        }

        let committed = applicationCeilingMiB + UInt64(guestMemoryMiB) + engine + safetyHeadroomMiB
        let available = processLimitMiB > committed ? processLimitMiB - committed : 0
        let gpuBudget = max(available, gpuBudgetFloorMiB)

        return MemoryBudgetPlan(
            processLimitMiB: processLimitMiB,
            guestMemoryMiB: guestMemoryMiB,
            gadgetCacheBudgetMiB: cacheBudget,
            engineOverheadMiB: engine,
            gpuBudgetMiB: gpuBudget,
            shortOfFloor: available < gpuBudgetFloorMiB
        )
    }
}
