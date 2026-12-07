// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Sequential milestones observed on the guest serial console during Android boot.
public enum BootMilestone: Int, CaseIterable, Comparable, Sendable {
    case starting = 0
    case kernelRunning = 1
    case androidStarting = 2
    case screenStarting = 3
    case ready = 4

    public static func < (lhs: BootMilestone, rhs: BootMilestone) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .starting: "Initializing Runtime"
        case .kernelRunning: "Linux 6.18 Kernel"
        case .androidStarting: "Android Init"
        case .screenStarting: "SurfaceFlinger"
        case .ready: "Boot Completed"
        }
    }
}

/// Incremental UTF-8 serial console scanner that detects Linux 6.18 and Android
/// `sys.boot_completed` transitions across arbitrary chunk boundaries.
public struct ConsoleBootScanner: Sendable {
    static let maximumLineBytes = 4096

    private static let bootCompletedMarkers = [
        "sys.boot_completed=1",
        "init: processing action (sys.boot_completed=1)",
        "apexd: BootCompleted",
    ]
    private static let recoveryMarker = "init: starting service 'recovery'"
    private static let surfaceFlingerMarker = "init: starting service 'surfaceflinger'"
    private static let androidInitMarker = "init: init first stage started!"
    private static let shutdownMarkers = [
        "init: Received sys.powerctl",
        "reboot: Power down",
        "reboot: Restarting system",
    ]

    private var pending = ""
    private var discarding = false
    private var completedThisBoot = false

    public private(set) var currentMilestone: BootMilestone = .starting
    public private(set) var bootCompletedCount = 0
    public private(set) var recoveryStartedCount = 0
    public private(set) var shutdownStartedCount = 0

    public struct LineEvent: Equatable, Sendable {
        public let line: String
        public let milestone: BootMilestone?
        public let bootCompleted: Bool
        public let recoveryStarted: Bool
        public let shutdownStarted: Bool
    }

    public init() {}

    public mutating func beginNewBoot() {
        pending.removeAll(keepingCapacity: true)
        discarding = false
        completedThisBoot = false
        currentMilestone = .starting
    }

    public mutating func feed(_ data: Data) -> [LineEvent] {
        feed(String(decoding: data, as: UTF8.self))
    }

    public mutating func feed(_ text: String) -> [LineEvent] {
        var events: [LineEvent] = []
        for scalar in text.unicodeScalars {
            if scalar == "\n" || scalar == "\r" {
                if !discarding, !pending.isEmpty {
                    events.append(processLine(pending))
                }
                pending.removeAll(keepingCapacity: true)
                discarding = false
            } else if !discarding {
                pending.unicodeScalars.append(scalar)
                if pending.utf8.count > Self.maximumLineBytes {
                    pending.removeAll(keepingCapacity: true)
                    discarding = true
                }
            }
        }
        return events
    }

    private mutating func processLine(_ line: String) -> LineEvent {
        var milestone: BootMilestone?
        var completed = false
        var recovery = false
        var shutdown = false

        if Self.bootCompletedMarkers.contains(where: { line.contains($0) }) {
            milestone = .ready
            if !completedThisBoot {
                completedThisBoot = true
                bootCompletedCount += 1
                completed = true
            }
        } else if line.contains(Self.recoveryMarker) {
            milestone = .ready
            recoveryStartedCount += 1
            recovery = true
        } else if line.contains(Self.surfaceFlingerMarker) {
            milestone = .screenStarting
        } else if line.contains(Self.androidInitMarker) {
            milestone = .androidStarting
        } else if line.hasPrefix("Linux version ") || line.contains("] Linux version ") {
            milestone = .kernelRunning
        }

        if let milestone, milestone > currentMilestone {
            currentMilestone = milestone
        }

        if Self.shutdownMarkers.contains(where: { line.contains($0) }) {
            shutdownStartedCount += 1
            shutdown = true
        }

        return LineEvent(
            line: line,
            milestone: milestone,
            bootCompleted: completed,
            recoveryStarted: recovery,
            shutdownStarted: shutdown
        )
    }
}
