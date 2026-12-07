// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI

@main
struct FoxVMApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            TabView {
                DashboardView(viewModel: viewModel)
                    .tabItem {
                        Label("Dashboard", systemImage: "cpu")
                    }

                StorageAndAppsView(viewModel: viewModel)
                    .tabItem {
                        Label("Storage & Apps", systemImage: "internaldrive")
                    }

                DiagnosticsView(viewModel: viewModel)
                    .tabItem {
                        Label("Diagnostics", systemImage: "waveform.path.ecg")
                    }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            Task {
                switch newPhase {
                case .background:
                    await viewModel.handleSceneBackgrounded()
                case .active:
                    await viewModel.handleSceneForegrounded()
                default:
                    break
                }
            }
        }
    }
}
