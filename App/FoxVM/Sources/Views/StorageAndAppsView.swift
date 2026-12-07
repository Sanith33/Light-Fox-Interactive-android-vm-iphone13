// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import SwiftUI

/// Storage management, APFS snapshot controls, and APK/OBB staging surface.
/// Disk and ADB operations bind to the native runtime in Milestones 2–5.
struct StorageAndAppsView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            List {
                Section("Virtual Disks (M2)") {
                    LabeledContent("System Image (ubd0r)", value: "LineageOS 24 EROFS (Read-Only)")
                    LabeledContent("Data Disk (ubd1)", value: "\(viewModel.configuration.dataDiskCapacityGiB) GiB Sparse GPT")
                    LabeledContent("Filesystem Locks", value: "Lock-Free (iOS Suspend Safe)")
                }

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
                    Text("ADB streaming installer, OBB staging, and per-app Dalvik compatibility switches activate once the LineageOS 24 runtime attaches in M1–M5.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Storage & Apps")
        }
    }
}
