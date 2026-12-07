# Light Fox Android VM (iPhone 13 Edition)

**An open-source, long-term Android virtual machine for iPhone 13 by Light Fox Interactive.**

> [!IMPORTANT]
> **Current Milestone: M0 (Repository, Modular iOS App Shell & CI Pipeline)**
> The repository currently provides the modular SwiftUI iOS application shell (`FoxVM`), pure Swift core (`FoxCore`), iPhone 13 Jetsam/GPU memory budget math, host device telemetry, and automated GitHub Actions macOS `.ipa` CI. Integration of the User-Mode Linux (`Kernarium`) virtualization runtime (`M1`) and KosmicKrisp Metal 4 backend (`M2`) follows the [Development Roadmap](docs/roadmap.md).

## Target Hardware & Requirements

- **Device:** Apple iPhone 13 (Apple A15 Bionic: 2x Avalanche + 4x Blizzard CPU, 4-core Apple8 GPU, 4 GB LPDDR4X RAM)
- **Host OS:** iOS 26.0 or later (required by KosmicKrisp's Metal 4 backend)
- **Jailbreak:** **Not required** (standard stock iOS)
- **Distribution:** Sideloading via AltStore, SideStore, Sideloadly, or personal Apple Developer signing (App Store Guidelines 2.5.2 & 1.1 prohibit OS-replicating virtual machines)

## Architecture Overview

- `Packages/FoxCore/`: Pure Swift domain models, iPhone 13 hardware profiles, Jetsam/GPU memory budget calculator, and engine-agnostic runtime protocols (`VMRuntimeControlling`). Zero UIKit dependency; unit-tested on both Linux and macOS CI.
- `App/FoxVM/`: Native SwiftUI + UIKit iOS application (`FoxVM`) using `App/project.yml` (XcodeGen) for reproducible project generation without requiring a local Mac.
- `scripts/verify-repo.py`: Local validation tool (SPDX license headers, secret/credential leak prevention, manifest parsing) runnable directly on Windows 11.
- `.github/workflows/ci.yml`: Automated pipeline running `FoxCore` tests on Linux and generating iOS `.ipa` builds on cloud macOS runners.

## Documentation

- [Modular Architecture](docs/architecture.md)
- [iPhone 13 Hardware & iOS Constraints](docs/iphone13-constraints.md)
- [Windows 11 → GitHub → Cloud macOS → iPhone 13 Pipeline](docs/ci-pipeline.md)
- [Development Roadmap (M0–M6)](docs/roadmap.md)
- [Contributing Guide](CONTRIBUTING.md)
- [Security Policy](SECURITY.md)

## License & Attribution

Licensed under **GPL-2.0-or-later** ([`LICENSE`](LICENSE), [`LICENSES/README.md`](LICENSES/README.md)).
This project builds upon research and runtime architecture from [`imxieyi/Kernarium`](https://github.com/imxieyi/Kernarium) (GPL-2.0-or-later).
