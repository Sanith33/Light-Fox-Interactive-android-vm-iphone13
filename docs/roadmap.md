# Development Roadmap (Milestones M0–M6)

Every milestone must be verified on a **physical iPhone 13** before advancing.

- **M0 — Toolchain, Governance & CI Proof (Current):** GPL-2.0-or-later repository, `FoxCore` pure Swift package + unit tests, `FoxVM` SwiftUI diagnostic shell, `XcodeGen` project generation, and automated GitHub Actions `.ipa` build sideloadable from Windows 11.
- **M1 — Minimal Bootable Guest:** Embed Kernarium's `KRuntime_Android_6_18_4K.xcframework` (UML 6.18 + Gadget Engine + AOT), boot LineageOS 24 at `1536 MiB` RAM to `sys.boot_completed`, and validate clean start/stop/restart cycles.
- **M2 — Metal 4 Display, Touch & Persistent Storage:** Wire `GuestMetalView` (`Virtio-GPU` -> `KosmicKrisp` -> `Metal 4`), multi-touch input, persistent `data.img`, lock-free `quiesce`/RAM hibernation, and `RequestGate`.
- **M3 — Native Management Interface & Snapshots:** Wire Dashboard controls, real-time CPU/RAM/VRAM/Thermal telemetry, APFS CoW `data.img` snapshots, backup/restore, and `session_record` diagnostics export.
- **M4 — Networking, Brave Browser & Media:** Enable `libslirp` + `virt_wifi`, ADB `abb_exec` APK installer, VideoToolbox `c2.v4l2.*` hardware video + audio, and validate Brave ARM64 (Sync, Shields, media playback, memory discipline).
- **M5 — Legacy 32-bit Gaming & Controller Suite:** Wire per-app `libkernarium_oldapp.so` toggle, `--bypass-low-target-sdk-block`, OBB/legacy-storage import helper, `/dev/uhid` gamepad mapping, and sustained 30-minute thermal benchmarks.
- **M6 — Hardening & Public Release:** Full license audit, reproducible release workflow, AltStore/SideStore `source.json`, and published iPhone 13 hardware compatibility matrix.
