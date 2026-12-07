// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import SwiftUI

/// Live host hardware capabilities, Jetsam limits, and Metal 4 verification.
struct DiagnosticsView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            let report = viewModel.hostReport
            List {
                Section("Host Device") {
                    LabeledContent("Hardware ID", value: report.deviceModel)
                    LabeledContent("OS", value: report.osVersionString)
                    LabeledContent("Physical RAM", value: "\(report.physicalMemoryMiB) MiB")
                    LabeledContent("Thermal State", value: report.thermalState.rawValue.capitalized)
                }

                Section("iOS Memory Limits") {
                    LabeledContent("Measured Jetsam Limit", value: "\(report.jetsamLimitMiB) MiB")
                    LabeledContent("Available Headroom", value: "\(report.availableMemoryHeadroomMiB) MiB")
                }

                Section("Metal & GPU Capabilities") {
                    LabeledContent("GPU Device", value: report.metalDeviceName)
                    LabeledContent("Metal 4 (KosmicKrisp)", value: report.supportsMetal4 ? "Supported" : "Unavailable")
                    LabeledContent("Apple8 Family (A15+)", value: report.supportsApple8Family ? "Supported" : "No")
                    LabeledContent("BC Texture Compression", value: report.supportsBCTextureCompression ? "Yes" : "No (Expected on iOS)")
                }

                Section {
                    Button("Refresh Host Readings") {
                        viewModel.refreshHostDiagnostics()
                    }
                }
            }
            .navigationTitle("Diagnostics")
        }
    }
}
