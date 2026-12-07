# Licensing Policy — Light Fox Interactive

This project is licensed under **GPL-2.0-or-later** (see the root [`LICENSE`](../LICENSE)), unless a file's explicit `SPDX-License-Identifier` header specifies another compatible license.

## Why GPL-2.0-or-later?

When integrating the User-Mode Linux (`6.18 LTS`) runtime framework from `imxieyi/Kernarium`, the iOS runtime links the **GPL-2.0-only** Linux kernel into the same executable binary. Consequently, all host application and runtime code linked into the final `.ipa` must remain GPL-2.0-compatible.

## License Mapping by Location

- `App/`, `Packages/`, `scripts/`: `GPL-2.0-or-later`
- `android/` overlays and guest-side Android components (future milestones): `Apache-2.0`
- Upstream patches (`dependencies/patches/`): retain the upstream project's license (`MIT`, `BSD-3-Clause`, `Apache-2.0`)
- Standard license texts reside in this directory (`Apache-2.0.txt`, `BSD-3-Clause.txt`, `MIT.txt`) and the root `LICENSE` (`GPL-2.0`).

Every Swift, C/C++, Objective-C++, Python, and Shell source file must begin with an `SPDX-License-Identifier:` comment header, enforced by `scripts/verify-repo.py`.
