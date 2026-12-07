// SPDX-License-Identifier: GPL-2.0-or-later

import MetalKit
import SwiftUI

/// Hosts the `MTKView` passed to `KRuntime_Android_6_18_4K` during guest execution.
struct GuestMetalSurfaceView: UIViewRepresentable {
    let metalView: MTKView

    func makeUIView(context: Context) -> MTKView {
        metalView
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}
}
