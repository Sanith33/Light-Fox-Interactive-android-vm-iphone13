// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import SwiftUI

/// Primary control dashboard for starting, stopping, restarting, tuning, and
/// interacting with the iPhone 13 Android virtual machine.
struct DashboardView: View {
    @Bindable var viewModel: AppViewModel
    @State private var showFullScreenDisplay = false
    @State private var showConsole = true
    @State private var autoOpenedThisBoot = false
    @State private var showFloatingControls = false

    var body: some View {
        NavigationStack {
            List {
                statusSection
                if let metalView = viewModel.metalView, viewModel.state.isActive, !showFullScreenDisplay {
                    displaySection(metalView: metalView)
                }
                controlsSection
                bootMilestonesSection
                profileSection
                budgetSection
                consoleSection
            }
            .navigationTitle("Light Fox VM")
            .onChange(of: viewModel.bootMilestone) { _, newMilestone in
                if newMilestone >= .screenStarting,
                   viewModel.state.isActive,
                   viewModel.metalView != nil,
                   !autoOpenedThisBoot {
                    autoOpenedThisBoot = true
                    showFullScreenDisplay = true
                }
            }
            .onChange(of: viewModel.state) { _, newState in
                if !newState.isActive {
                    autoOpenedThisBoot = false
                    showFullScreenDisplay = false
                }
            }
            .fullScreenCover(isPresented: $showFullScreenDisplay) {
                if let metalView = viewModel.metalView {
                    fullScreenAndroidView(metalView: metalView)
                }
            }
        }
    }

    private func fullScreenAndroidView(metalView: FoxGuestMetalView) -> some View {
        ZStack(alignment: .trailing) {
            Color.black.ignoresSafeArea()
            GuestMetalSurfaceView(metalView: metalView)
                .ignoresSafeArea(.container, edges: .bottom)

            if showFloatingControls {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(duration: 0.25)) {
                            showFloatingControls = false
                        }
                    }

                VStack(alignment: .trailing, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(viewModel.state.label)
                            .font(.caption.weight(.semibold))
                        if viewModel.telemetry.framesPerSecond > 0 {
                            Text("\(viewModel.telemetry.framesPerSecond) fps")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            showFloatingControls = false
                            showFullScreenDisplay = false
                        } label: {
                            Label("Dashboard", systemImage: "rectangle.compress.vertical")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    HStack(spacing: 16) {
                        Button {
                            viewModel.sendAndroidKey(.back)
                        } label: {
                            Image(systemName: "chevron.backward")
                        }
                        .accessibilityLabel("Android Back")

                        Button {
                            viewModel.sendAndroidKey(.home)
                        } label: {
                            Image(systemName: "circle")
                        }
                        .accessibilityLabel("Android Home")

                        Button {
                            viewModel.sendAndroidKey(.volumeDown)
                        } label: {
                            Image(systemName: "speaker.wave.1")
                        }
                        .accessibilityLabel("Volume Down")

                        Button {
                            viewModel.sendAndroidKey(.volumeUp)
                        } label: {
                            Image(systemName: "speaker.wave.3")
                        }
                        .accessibilityLabel("Volume Up")

                        Button {
                            viewModel.sendAndroidKey(.power)
                        } label: {
                            Image(systemName: "power")
                        }
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                                viewModel.holdAndroidPowerKey()
                            }
                        )
                        .accessibilityLabel("Android Power")
                    }
                    .font(.body.weight(.semibold))
                }
                .padding(14)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.trailing, 14)
            } else {
                Button {
                    withAnimation(.spring(duration: 0.25)) {
                        showFloatingControls = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.vertical, 14)
                        .padding(.horizontal, 7)
                        .background(.black.opacity(0.45), in: Capsule())
                }
                .padding(.trailing, 4)
                .accessibilityLabel("VM Controls")
            }
        }
    }

    private var statusSection: some View {
        Section("Android Guest") {
            LabeledContent(
                "Runtime",
                value: viewModel.isNativeRuntimeAvailable ? "Kernarium 6.18 (Native)" : "M0 Simulation"
            )
            LabeledContent(
                "System Image",
                value: viewModel.releaseManager.state.isReady ? "LineageOS 24 Ready" : "Not Installed"
            )
            LabeledContent("Status", value: viewModel.state.label)
            Text(viewModel.statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let error = viewModel.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            if viewModel.state == .running || viewModel.state == .booting {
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

    private func displaySection(metalView: FoxGuestMetalView) -> some View {
        Section("Guest Display (Metal 4 / Touch)") {
            GuestMetalSurfaceView(metalView: metalView)
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            Button {
                showFullScreenDisplay = true
            } label: {
                Label("Open Android Full Screen", systemImage: "arrow.up.left.and.arrow.down.right")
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

    private var bootMilestonesSection: some View {
        Section("Boot Milestones (M1)") {
            ForEach(BootMilestone.allCases, id: \.rawValue) { milestone in
                let reached = viewModel.state.isActive && viewModel.bootMilestone >= milestone
                HStack {
                    Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(reached ? .green : .secondary)
                    Text(milestone.label)
                    Spacer()
                }
            }
            LabeledContent("Completed Boots", value: "\(viewModel.bootCompletedCount)")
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

            Picker("Guest RAM", selection: $viewModel.configuration.guestMemoryMiB) {
                ForEach(IPhone13Hardware.guestMemoryPresetsMiB, id: \.self) { size in
                    Text("\(size) MiB").tag(size)
                }
            }
            .disabled(viewModel.state.isActive)

            Picker("CPU Engine", selection: $viewModel.configuration.engineMode) {
                ForEach(RuntimeEngineMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .disabled(viewModel.state.isActive)

            Toggle("Enable AOT Cache", isOn: $viewModel.configuration.enableAOT)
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
                    "Configuration approaches iOS Jetsam ceiling (\(plan.processLimitMiB) MiB); 896 MiB is recommended without increased-memory-limit.",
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

    private var consoleSection: some View {
        Section {
            DisclosureGroup("Serial Console (\(viewModel.consoleLines.count) lines)", isExpanded: $showConsole) {
                if viewModel.consoleLines.isEmpty {
                    Text("No guest console output yet.")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(viewModel.consoleLines.suffix(80).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                }
            }
        }
    }
}
