// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Execution engine selector passed to `kernarium_runtime_boot.use_jit`.
public enum RuntimeEngineMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case gadgets
    case auto
    case jit

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gadgets: "Gadget Interpreter + AOT (Default)"
        case .auto: "Runtime Auto"
        case .jit: "JIT (Requires StikDebug)"
        }
    }

    /// Maps to `KERNARIUM_RUNTIME_ENGINE_*` values.
    public var cStatement: UInt32 {
        switch self {
        case .auto: 0
        case .jit: 1
        case .gadgets: 2
        }
    }
}

/// Pinned LineageOS 24 guest artifact metadata from `imxieyi/Kernarium`.
public struct GuestReleaseDescriptor: Equatable, Sendable {
    public let releaseID: String
    public let displayName: String
    public let systemArchiveURL: URL
    public let aotArchiveURL: URL?
    public let requiredRelativePaths: [String]

    public init(
        releaseID: String,
        displayName: String,
        systemArchiveURL: URL,
        aotArchiveURL: URL?,
        requiredRelativePaths: [String] = [
            "release-manifest.json",
            "boot/kernel-command-line.txt",
            "guest/partition-layout.json",
            "guest/system.img",
        ]
    ) {
        self.releaseID = releaseID
        self.displayName = displayName
        self.systemArchiveURL = systemArchiveURL
        self.aotArchiveURL = aotArchiveURL
        self.requiredRelativePaths = requiredRelativePaths
    }

    public static let lineage24Andarium12 = GuestReleaseDescriptor(
        releaseID: "lineage24-mainline6.18-4k-20261201-los24-r33",
        displayName: "LineageOS 24 (Android 17 / Kernel 6.18)",
        systemArchiveURL: URL(
            string: "https://github.com/imxieyi/Kernarium/releases/download/andarium-1.2/lineage24-mainline6.18-4k-20261201-los24-r33.tar.gz"
        )!,
        aotArchiveURL: URL(
            string: "https://github.com/imxieyi/Kernarium/releases/download/andarium-1.2/lineage24-mainline6.18-4k-20261201-los24-r33-aot.tar.gz"
        )!
    )
}

/// Validates host paths against User-Mode Linux `ubd<n>=` kernel argument rules
/// (no whitespace, comma, colon, or double quote).
public enum DiskPath {
    private static let forbiddenUTF8Bytes: Set<UInt8> = [
        0x20, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0xa0, 0x22, 0x2c, 0x3a,
    ]

    public static func isUsable(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        return !path.utf8.contains { forbiddenUTF8Bytes.contains($0) }
    }
}

/// Installation and readiness state of the staged LineageOS 24 guest files.
public enum GuestBundleState: Equatable, Sendable {
    case notInstalled
    case installing(stage: String, progress: Double?)
    case ready(GuestBundleSummary)
    case failed(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

/// Verified paths and sizes of a staged LineageOS 24 release on disk.
public struct GuestBundleSummary: Equatable, Sendable {
    public let releaseID: String
    public let releaseDirectoryPath: String
    public let dataDiskPath: String
    public let systemImageSizeBytes: UInt64
    public let dataDiskExists: Bool
    public let dataDiskSizeBytes: UInt64
    public let hasAOTCache: Bool

    public init(
        releaseID: String,
        releaseDirectoryPath: String,
        dataDiskPath: String,
        systemImageSizeBytes: UInt64,
        dataDiskExists: Bool,
        dataDiskSizeBytes: UInt64,
        hasAOTCache: Bool
    ) {
        self.releaseID = releaseID
        self.releaseDirectoryPath = releaseDirectoryPath
        self.dataDiskPath = dataDiskPath
        self.systemImageSizeBytes = systemImageSizeBytes
        self.dataDiskExists = dataDiskExists
        self.dataDiskSizeBytes = dataDiskSizeBytes
        self.hasAOTCache = hasAOTCache
    }
}
