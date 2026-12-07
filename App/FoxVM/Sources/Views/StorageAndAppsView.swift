// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import SwiftUI
import UniformTypeIdentifiers

/// Guest release downloader, local archive importer, data disk manager,
/// and roadmap placeholders for M2–M5 storage/APK features.
struct StorageAndAppsView: View {
    @Bindable var viewModel: AppViewModel
    @State private var showArchiveImporter = false
    @State private var includeAOTDownload = true

    var body: some View {
        NavigationStack {
            List {
                lineageReleaseSection
                virtualDisksSection
                Section("Backups & Snapshots (M3)") {
                    Label("APFS Clone Snapshots", systemImage: "externaldrive.badge.timemachine")
                    Text("Pre-update and manual snapshots clone guest data.img without duplicating untouched blocks.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("Packages & Legacy Gaming (M4–M5)") {
                    Label("APK / XAPK / OBB Installer", systemImage: "shippingbox")
                    Label("Brave Browser (ARM64) Readiness", systemImage: "safari")
                    Label("32-bit OldApp Dalvik Shim", systemImage: "gamecontroller")
                    Text("ADB streaming installer, OBB staging, and per-app Dalvik compatibility switches activate in M4–M5.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Storage & Apps")
            .fileImporter(
                isPresented: $showArchiveImporter,
                allowedContentTypes: [.gzip, .archive, .data],
                allowsMultipleSelection: false
            ) { result in
                guard case .success(let urls) = result, let url = urls.first else { return }
                Task {
                    await viewModel.releaseManager.importLocalArchive(from: url)
                }
            }
        }
    }

    @ViewBuilder
    private var lineageReleaseSection: some View {
        Section("LineageOS 24 System Image (M1)") {
            switch viewModel.releaseManager.state {
            case .notInstalled:
                Text(viewModel.releaseManager.descriptor.displayName)
                    .font(.subheadline.weight(.medium))
                Toggle("Include AOT Cache (+150 MiB)", isOn: $includeAOTDownload)
                Button {
                    Task {
                        await viewModel.releaseManager.downloadAndInstall(includeAOT: includeAOTDownload)
                    }
                } label: {
                    Label("Download LineageOS 24 (~1.05 GiB)", systemImage: "arrow.down.circle.fill")
                }
                .disabled(viewModel.state.isActive)

                Button {
                    showArchiveImporter = true
                } label: {
                    Label("Import .tar.gz from Files", systemImage: "folder")
                }
                .disabled(viewModel.state.isActive)

            case .installing(let stage, let progress):
                VStack(alignment: .leading, spacing: 8) {
                    Text(stage)
                        .font(.subheadline)
                    if let progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView()
                    }
                }
                Button(role: .destructive) {
                    viewModel.releaseManager.cancelInstall()
                } label: {
                    Label("Cancel Installation", systemImage: "xmark.circle")
                }

            case .ready(let summary):
                LabeledContent("Release", value: summary.releaseID)
                LabeledContent("System Disk", value: formatBytes(summary.systemImageSizeBytes))
                LabeledContent("AOT Cache", value: summary.hasAOTCache ? "Installed" : "Not Installed")
                LabeledContent(
                    "Data Disk (data.img)",
                    value: summary.dataDiskExists ? formatBytes(summary.dataDiskSizeBytes) : "Created on First Boot"
                )
                Button {
                    showArchiveImporter = true
                } label: {
                    Label("Import / Update Archive (.tar.gz)", systemImage: "folder")
                }
                .disabled(viewModel.state.isActive)

                if summary.dataDiskExists {
                    Button(role: .destructive) {
                        viewModel.releaseManager.deleteDataDisk()
                    } label: {
                        Label("Erase Guest Data Disk (data.img)", systemImage: "trash")
                    }
                    .disabled(viewModel.state.isActive)
                }

                Button(role: .destructive) {
                    viewModel.releaseManager.deleteRelease()
                } label: {
                    Label("Remove System Image", systemImage: "trash.slash")
                }
                .disabled(viewModel.state.isActive)

            case .failed(let message):
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                Button {
                    Task {
                        await viewModel.releaseManager.downloadAndInstall(includeAOT: includeAOTDownload)
                    }
                } label: {
                    Label("Retry Download", systemImage: "arrow.clockwise")
                }
                Button {
                    showArchiveImporter = true
                } label: {
                    Label("Import .tar.gz from Files", systemImage: "folder")
                }
            }
        }
    }

    private var virtualDisksSection: some View {
        Section("Virtual Disks") {
            LabeledContent("System Image (ubd0r)", value: "LineageOS 24 EROFS (Read-Only)")
            Picker("Data Disk Size", selection: $viewModel.configuration.dataDiskCapacityGiB) {
                Text("8 GiB").tag(8)
                Text("16 GiB").tag(16)
                Text("32 GiB").tag(32)
            }
            .disabled(viewModel.state.isActive)
            LabeledContent("Filesystem Locks", value: "Lock-Free (iOS Suspend Safe)")
        }
    }

    private func formatBytes(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
