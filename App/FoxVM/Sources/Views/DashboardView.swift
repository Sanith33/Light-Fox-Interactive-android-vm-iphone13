// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import SwiftUI

/// Primary control dashboard for starting, stopping, restarting, and tuning
/// the iPhone 13 Android virtual machine.
struct DashboardView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        NavigationStack {
            List {
                statusSection
                controlsSection
                profileSection
                budgetSection
            }
            .navigationTitle("Light Fox VM")
        }
    }

    private var statusSection: some View {
        Section("Android Guest") {
            LabeledContent("Status", value: viewModel.state.label)
            Text(viewModel.statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let error = viewModel.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            if viewModel.state == .running {
                LabeledContent("CPU Load", value: "\(viewModel.telemetry.cpuPercent)%")
                LabeledContent(
                    "Guest RAM",
                    value: "\(viewModel.telemetry.guestMemoryUsedMiB) / \(viewModel.telemetry.guestMemoryAllocatedMiB) MiB"
                )
                LabeledContent(
                    "Metal GPU Pool",
                    value: "\(viewModel.telemetry.gpuMemoryUsedMiB) / \(viewModel.telemetry.gpuMemoryBudgetMiB) MiB"
                )
                LabeledContent("Frame Rate", value: "\(viewModel.telemetry.framesPerSecond) fps")
            }
        }
    }

    private var controlsSection: some View {
        Section("Lifecycle") {
            HStack(spacing: 12) {
                Button {
                    Task { await viewModel.startVM() }
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isBusy || viewModel.state.isActive)

                Button(role: .destructive) {
                    Task { await viewModel.shutdownVM() }
                } label: {
                    Label("Shutdown", systemImage: "power")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isBusy || !viewModel.state.isActive)
            }

            Button {
                Task { await viewModel.restartVM() }
            } label: {
                Label("Restart Android", systemImage: "arrow.clockwise")
            }
            .disabled(viewModel.isBusy || !viewModel.state.isActive)
        }
    }

    private var profileSection: some View {
        Section {
            Picker("Profile", selection: $viewModel.selectedProfile) {
                ForEach(PerformanceProfile.allCases) { profile in
                    Text(profile.displayName).tag(profile)
                }
            }
            .disabled(viewModel.state.isActive)

            Text(viewModel.selectedProfile.summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("iPhone 13 Performance Profile")
        }
    }

    private var budgetSection: some View {
        let plan = viewModel.activeMemoryPlan
        return Section {
            LabeledContent("vCPUs", value: "\(viewModel.configuration.vcpuCount)")
            LabeledContent("Guest RAM", value: "\(plan.guestMemoryMiB) MiB")
            LabeledContent("Gadget Cache Cap", value: "\(plan.gadgetCacheBudgetMiB) MiB")
            LabeledContent("Host Metal Budget", value: "\(plan.gpuBudgetMiB) MiB")
            if plan.shortOfFloor {
                Label(
                    "Configuration approaches iOS Jetsam ceiling; lower RAM or vCPUs.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.footnote)
                .foregroundStyle(.orange)
            }
        } header: {
            Text("Memory & GPU Budget")
        } footer: {
            Text("Derived from device Jetsam limit (\(plan.processLimitMiB) MiB) to protect stability on 4 GB RAM.")
        }
    }
}
