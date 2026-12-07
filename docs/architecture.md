# Modular Architecture

## Dependency Direction

Light Fox Android VM separates presentation, domain logic, C ABI runtime bridging, and virtualization engines into strict acyclic layers:

```text
App/FoxVM (SwiftUI + UIKit + MetalKit)
  └──> Packages/FoxCore (Pure Swift: Models, Profiles, Memory Budget, Runtime Protocols)
  └──> Bridge (M1+: ObjC++ / C ABI Wrapper around KernariumRuntime.h)
         └──> Runtime Engine (M1+: UML 6.18 Kernel + Gadget/AOT CPU + Sparse MMU)
         └──> Graphics & Media (M2+: Virtio-GPU -> virglrenderer -> Zink -> KosmicKrisp -> Metal 4)
         └──> Storage & Network (M2+/M4+: Lock-free UBD GPT, APFS Snapshots, libslirp, vsock)
```

## Module Ownership

- **`Packages/FoxCore`**: Pure Swift package with zero `UIKit` or `Metal` imports. Owns hardware profiles (`iPhone13Profile`), performance profiles (`Eco`, `Balanced`, `Legacy Gaming`), Jetsam/GPU memory budget math (`MemoryBudgetCalculator`), and engine-agnostic protocols (`VMRuntimeControlling`).
- **`App/FoxVM`**: Native iOS application UI (`Dashboard`, `Storage & Apps`, `Diagnostics`) plus iOS-specific hardware diagnostics (`HostDiagnosticsReader`). Never calls C/C++ runtime internals directly—all VM actions flow through `VMRuntimeControlling`.
- **Runtime Bridge (`M1+`)**: Isolates the `GPL-2.0-only` User-Mode Linux kernel + C++20 runtime behind plain-C headers, managing lifecycle `quiesce`, `RequestGate` GPU locking, and RAM hibernation.
