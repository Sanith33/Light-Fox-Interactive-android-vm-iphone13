// SPDX-License-Identifier: GPL-2.0-or-later

import Darwin
import FoxCore
import Foundation
import Metal
import UIKit

/// Reads authentic host hardware, Jetsam memory headroom, Metal 4 support, and
/// thermal state from the running iPhone / Simulator.
enum HostDiagnosticsReader {
    @MainActor
    static func capture() -> HostCapabilitiesReport {
        let processInfo = ProcessInfo.processInfo
        let physicalMiB = processInfo.physicalMemory / (1024 * 1024)
        let vmStats = readTaskVMStats()
        let headroomMiB = (vmStats?.limitRemainingBytes ?? 0) / (1024 * 1024)
        let jetsamMiB: UInt64 = if let vmStats {
            vmStats.limitRemainingBytes > 0
                ? (vmStats.footprintBytes + vmStats.limitRemainingBytes) / (1024 * 1024)
                : vmStats.footprintBytes / (1024 * 1024)
        } else {
            0
        }

        let device = MTLCreateSystemDefaultDevice()
        let metalName = device?.name ?? "Unavailable"
        let supportsApple8 = device?.supportsFamily(.apple8) ?? false
        let supportsBC = device?.supportsBCTextureCompression ?? false
        let supportsMetal4: Bool
        if #available(iOS 26.0, *), let device {
            supportsMetal4 = device.responds(to: NSSelectorFromString("makeMTL4CommandQueue"))
        } else {
            supportsMetal4 = false
        }

        return HostCapabilitiesReport(
            deviceModel: hardwareModelIdentifier(),
            osVersionString: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            physicalMemoryMiB: physicalMiB,
            jetsamLimitMiB: jetsamMiB,
            availableMemoryHeadroomMiB: headroomMiB,
            metalDeviceName: metalName,
            supportsMetal4: supportsMetal4,
            supportsApple8Family: supportsApple8,
            supportsBCTextureCompression: supportsBC,
            thermalState: mapThermalState(processInfo.thermalState)
        )
    }

    static func mapThermalState(_ state: ProcessInfo.ThermalState) -> ThermalSeverity {
        switch state {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .nominal
        }
    }

    private static func readTaskVMStats() -> (footprintBytes: UInt64, limitRemainingBytes: UInt64)? {
        let vmInfoCount = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        var info = task_vm_info_data_t()
        var count = vmInfoCount
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(ProcessTaskPort.current, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS, count >= vmInfoCount else {
            return nil
        }
        return (UInt64(info.phys_footprint), UInt64(info.limit_bytes_remaining))
    }

    private static func hardwareModelIdentifier() -> String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        guard size > 0 else { return "Unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &buffer, &size, nil, 0)
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
