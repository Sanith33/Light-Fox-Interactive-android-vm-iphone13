// SPDX-License-Identifier: GPL-2.0-or-later

import FoxCore
import XCTest
@testable import FoxVM

final class FoxVMTests: XCTestCase {
    @MainActor
    func testAppViewModelLifecycleAndBudget() async {
        let runtime = MockVMRuntime(stepDelayNanoseconds: 0)
        let stubHost = HostCapabilitiesReport(
            deviceModel: "iPhone14,5",
            osVersionString: "iOS 26.0",
            physicalMemoryMiB: 4096,
            jetsamLimitMiB: 2867,
            availableMemoryHeadroomMiB: 2800,
            metalDeviceName: "Apple A15 GPU",
            supportsMetal4: true,
            supportsApple8Family: true,
            supportsBCTextureCompression: false,
            thermalState: .nominal
        )
        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("foxvm-tests-\(UUID().uuidString)", isDirectory: true)
        let releaseManager = GuestReleaseManager(baseDirectoryURL: tempBase)
        let vm = AppViewModel(runtime: runtime, hostReport: stubHost, releaseManager: releaseManager)

        XCTAssertEqual(vm.state, .stopped)
        XCTAssertFalse(vm.activeMemoryPlan.shortOfFloor)
        XCTAssertEqual(vm.activeMemoryPlan.gpuBudgetMiB, 525)

        await vm.startVM()
        XCTAssertEqual(vm.state, .running)
        XCTAssertEqual(vm.bootMilestone, .ready)
        XCTAssertEqual(vm.bootCompletedCount, 1)

        await vm.handleSceneBackgrounded()
        XCTAssertEqual(vm.state, .hibernated)

        await vm.handleSceneForegrounded()
        XCTAssertEqual(vm.state, .running)

        await vm.shutdownVM()
        XCTAssertEqual(vm.state, .stopped)

        try? FileManager.default.removeItem(at: tempBase)
    }

    @MainActor
    func testSideloadedJetsamLimitSelectsSafeGuestMemory() {
        let runtime = MockVMRuntime(stepDelayNanoseconds: 0)
        let sideloadHost = HostCapabilitiesReport(
            deviceModel: "iPhone14,5",
            osVersionString: "iOS 27.2.1",
            physicalMemoryMiB: 3661,
            jetsamLimitMiB: 2098,
            availableMemoryHeadroomMiB: 2063,
            metalDeviceName: "Apple A15 GPU",
            supportsMetal4: false,
            supportsApple8Family: true,
            supportsBCTextureCompression: false,
            thermalState: .nominal
        )
        let tempBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("foxvm-tests-\(UUID().uuidString)", isDirectory: true)
        let releaseManager = GuestReleaseManager(baseDirectoryURL: tempBase)
        let vm = AppViewModel(runtime: runtime, hostReport: sideloadHost, releaseManager: releaseManager)

        XCTAssertLessThanOrEqual(vm.configuration.guestMemoryMiB, 1280)
        XCTAssertFalse(vm.activeMemoryPlan.shortOfFloor)

        try? FileManager.default.removeItem(at: tempBase)
    }
}
