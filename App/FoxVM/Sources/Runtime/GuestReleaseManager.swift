// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import Foundation
import Observation

/// Downloads, imports, extracts, and verifies LineageOS 24 guest release files
/// and manages the guest's writable `data.img` storage on iPhone.
@MainActor
@Observable
final class GuestReleaseManager {
    private(set) var state: GuestBundleState = .notInstalled
    private(set) var descriptor: GuestReleaseDescriptor = .lineage24Andarium12

    private var activeDownloadTask: URLSessionDownloadTask?
    private var activeDelegate: DownloadProgressDelegate?
    private var isCancelled = false

    let releaseDirectoryURL: URL
    let dataDiskURL: URL
    let sessionRecordURL: URL
    private let stagingDirectoryURL: URL

    init(baseDirectoryURL: URL? = nil) {
        let storageRoot: URL
        if let baseDirectoryURL {
            storageRoot = baseDirectoryURL
        } else {
            // `Library/FoxVM` avoids the space in `Application Support`, which UML's `ubd`
            // kernel argument parser refuses.
            let libraryRoot = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
                .appendingPathComponent("FoxVM", isDirectory: true)
            Self.migrateLegacyApplicationSupportIfNeeded(to: libraryRoot)
            storageRoot = libraryRoot
        }
        self.releaseDirectoryURL = storageRoot
            .appendingPathComponent("releases", isDirectory: true)
            .appendingPathComponent("lineage24", isDirectory: true)
        self.dataDiskURL = storageRoot
            .appendingPathComponent("instances", isDirectory: true)
            .appendingPathComponent("default", isDirectory: true)
            .appendingPathComponent("data.img", isDirectory: false)
        self.sessionRecordURL = storageRoot
            .appendingPathComponent("instances", isDirectory: true)
            .appendingPathComponent("default", isDirectory: true)
            .appendingPathComponent("session-record.txt", isDirectory: false)
        self.stagingDirectoryURL = storageRoot
            .appendingPathComponent("staging", isDirectory: true)
        refreshState()
    }

    private static func migrateLegacyApplicationSupportIfNeeded(to newRoot: URL) {
        let fm = FileManager.default
        guard let legacyAppSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        let legacyRoot = legacyAppSupport.appendingPathComponent("FoxVM", isDirectory: true)
        guard fm.fileExists(atPath: legacyRoot.path) else { return }

        try? fm.createDirectory(at: newRoot, withIntermediateDirectories: true)
        for folder in ["releases", "instances"] {
            let src = legacyRoot.appendingPathComponent(folder, isDirectory: true)
            let dst = newRoot.appendingPathComponent(folder, isDirectory: true)
            if fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) {
                try? fm.moveItem(at: src, to: dst)
            }
        }
    }

    func refreshState() {
        let fm = FileManager.default
        let allPresent = descriptor.requiredRelativePaths.allSatisfy { rel in
            fm.fileExists(atPath: releaseDirectoryURL.appendingPathComponent(rel).path)
        }
        guard allPresent else {
            if case .installing = state { return }
            state = .notInstalled
            return
        }

        let sysPath = releaseDirectoryURL.appendingPathComponent("guest/system.img").path
        let sysAttrs = (try? fm.attributesOfItem(atPath: sysPath)) ?? [:]
        let sysBytes = (sysAttrs[.size] as? NSNumber)?.uint64Value ?? 0

        let dataExists = fm.fileExists(atPath: dataDiskURL.path)
        let dataAttrs = dataExists ? ((try? fm.attributesOfItem(atPath: dataDiskURL.path)) ?? [:]) : [:]
        let dataBytes = (dataAttrs[.size] as? NSNumber)?.uint64Value ?? 0

        let aotExists = fm.fileExists(atPath: releaseDirectoryURL.appendingPathComponent("aot").path)
            || fm.fileExists(atPath: releaseDirectoryURL.appendingPathComponent("release-aot.json").path)

        state = .ready(
            GuestBundleSummary(
                releaseID: descriptor.releaseID,
                releaseDirectoryPath: releaseDirectoryURL.path,
                dataDiskPath: dataDiskURL.path,
                systemImageSizeBytes: sysBytes,
                dataDiskExists: dataExists,
                dataDiskSizeBytes: dataBytes,
                hasAOTCache: aotExists
            )
        )
    }

    func downloadAndInstall(includeAOT: Bool = true) async {
        guard case .installing = state else {
            isCancelled = false
            do {
                try ensureBaseDirectories()
                state = .installing(stage: "Downloading LineageOS 24 image (~1.05 GiB)...", progress: 0)
                let systemTar = try await downloadFile(from: descriptor.systemArchiveURL, stageLabel: "Downloading LineageOS 24 image")
                defer { try? FileManager.default.removeItem(at: systemTar) }

                state = .installing(stage: "Extracting system.img (streaming)...", progress: 0)
                try await extractAndStage(archiveURL: systemTar, targetDirectory: releaseDirectoryURL, replaceExisting: true)

                if includeAOT, let aotURL = descriptor.aotArchiveURL {
                    state = .installing(stage: "Downloading AOT cache (~150 MiB)...", progress: 0)
                    let aotTar = try await downloadFile(from: aotURL, stageLabel: "Downloading AOT cache")
                    defer { try? FileManager.default.removeItem(at: aotTar) }

                    state = .installing(stage: "Extracting AOT cache...", progress: nil)
                    try await extractAndStage(archiveURL: aotTar, targetDirectory: releaseDirectoryURL, replaceExisting: false)
                }

                refreshState()
                if case .notInstalled = state {
                    state = .failed("Extracted archive is missing required LineageOS 24 files.")
                }
            } catch is CancellationError {
                state = .notInstalled
            } catch {
                if isCancelled {
                    state = .notInstalled
                } else {
                    state = .failed(error.localizedDescription)
                }
            }
            return
        }
    }

    func importLocalArchive(from pickedURL: URL) async {
        isCancelled = false
        let didStartAccess = pickedURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                pickedURL.stopAccessingSecurityScopedResource()
            }
        }
        do {
            try ensureBaseDirectories()
            state = .installing(stage: "Importing \(pickedURL.lastPathComponent)...", progress: nil)
            let isAOT = pickedURL.lastPathComponent.localizedCaseInsensitiveContains("aot")
            try await extractAndStage(
                archiveURL: pickedURL,
                targetDirectory: releaseDirectoryURL,
                replaceExisting: !isAOT
            )
            refreshState()
            if case .notInstalled = state {
                state = .failed("Imported archive did not contain required LineageOS 24 release files.")
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func cancelInstall() {
        isCancelled = true
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        activeDelegate = nil
        state = .notInstalled
    }

    func deleteDataDisk() {
        try? FileManager.default.removeItem(at: dataDiskURL)
        try? FileManager.default.removeItem(at: sessionRecordURL)
        refreshState()
    }

    func deleteRelease() {
        try? FileManager.default.removeItem(at: releaseDirectoryURL)
        refreshState()
    }

    private func ensureBaseDirectories() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dataDiskURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: releaseDirectoryURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private func downloadFile(from url: URL, stageLabel: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let delegate = DownloadProgressDelegate(
                onProgress: { [weak self] written, expected in
                    Task { @MainActor [weak self] in
                        guard let self, !self.isCancelled else { return }
                        let fraction = expected > 0 ? min(1.0, Double(written) / Double(expected)) : nil
                        let mbWritten = written / (1024 * 1024)
                        let label = expected > 0
                            ? "\(stageLabel) (\(mbWritten) / \(expected / (1024 * 1024)) MiB)..."
                            : "\(stageLabel) (\(mbWritten) MiB)..."
                        self.state = .installing(stage: label, progress: fraction)
                    }
                },
                onComplete: { [weak self] result in
                    Task { @MainActor [weak self] in
                        self?.activeDownloadTask = nil
                        self?.activeDelegate = nil
                        continuation.resume(with: result)
                    }
                }
            )
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: url)
            self.activeDelegate = delegate
            self.activeDownloadTask = task
            task.resume()
        }
    }

    private func extractAndStage(archiveURL: URL, targetDirectory: URL, replaceExisting: Bool) async throws {
        let staging = stagingDirectoryURL.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try await Task.detached(priority: .userInitiated) { [weak self] in
            let fm = FileManager.default
            defer { try? fm.removeItem(at: staging) }
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)

            try FoxTarExtractor.extractTarGz(
                atPath: archiveURL.path,
                toDirectory: staging.path,
                progress: { bytes in
                    Task { @MainActor [weak self] in
                        guard let self, !self.isCancelled else { return }
                        let mb = bytes / (1024 * 1024)
                        self.state = .installing(stage: "Extracting guest files (\(mb) MiB)...", progress: nil)
                    }
                }
            )

            let sourceRoot = Self.resolveExtractedRoot(in: staging)
            if replaceExisting {
                try? fm.removeItem(at: targetDirectory)
                try fm.createDirectory(at: targetDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: sourceRoot, to: targetDirectory)
            } else {
                try fm.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
                let items = try fm.contentsOfDirectory(at: sourceRoot, includingPropertiesForKeys: nil)
                for item in items {
                    let dest = targetDirectory.appendingPathComponent(item.lastPathComponent, isDirectory: false)
                    try? fm.removeItem(at: dest)
                    try fm.moveItem(at: item, to: dest)
                }
            }
        }.value
    }

    nonisolated private static func resolveExtractedRoot(in staging: URL) -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: staging.appendingPathComponent("release-manifest.json").path) {
            return staging
        }
        if let children = try? fm.contentsOfDirectory(
            at: staging,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ), children.count == 1,
           (try? children[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return children[0]
        }
        return staging
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let onComplete: @Sendable (Result<URL, Error>) -> Void
    private let lock = NSLock()
    private var finished = false

    init(
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        onComplete: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let fm = FileManager.default
        let tempCopy = fm.temporaryDirectory.appendingPathComponent("foxvm-\(UUID().uuidString).tar.gz")
        do {
            if fm.fileExists(atPath: tempCopy.path) {
                try fm.removeItem(at: tempCopy)
            }
            try fm.moveItem(at: location, to: tempCopy)
            finish(with: .success(tempCopy), session: session)
        } catch {
            finish(with: .failure(error), session: session)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error), session: session)
        }
    }

    private func finish(with result: Result<URL, Error>, session: URLSession) {
        let shouldDeliver = lock.withLock { () -> Bool in
            guard !finished else { return false }
            finished = true
            return true
        }
        if shouldDeliver {
            session.finishTasksAndInvalidate()
            onComplete(result)
        }
    }
}
