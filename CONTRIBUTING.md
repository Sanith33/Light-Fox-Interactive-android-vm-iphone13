# Contributing to Light Fox Android VM

Thank you for contributing to Light Fox Interactive's open-source Android VM project.

## Engineering Standards

1. **Stability First:** Never bypass memory safety, lock-free iOS rules, or Jetsam budget bounds for a quick demo.
2. **Evidence & Real Hardware:** Performance claims and compatibility entries must state the exact iPhone 13 iOS version, guest RAM configuration, and performance profile tested.
3. **Strict Modularity:** Keep `FoxCore` free of `UIKit`, `SwiftUI`, and private C++ runtime headers. UI views communicate with the virtualization engine exclusively through `FoxCore` contracts.
4. **License Headers:** Every source file (`*.swift`, `*.py`, `*.sh`, `*.c`, `*.cpp`, `*.h`, `*.hpp`, `*.mm`) must carry an `SPDX-License-Identifier: GPL-2.0-or-later` (or documented subsystem license) header on line 1 or 2.
5. **No Secrets:** Never commit `.p12` certificates, `.mobileprovision` files, Apple Team IDs, SSH keys, or personal paths. Put local signing settings only in `App/FoxVM/Config/Signing.local.xcconfig` (git-ignored).

## Local Validation (Windows 11 / Linux / macOS)

Before pushing a commit or opening a pull request:

```sh
python scripts/verify-repo.py
```

On macOS or Linux with Swift installed:

```sh
swift test --package-path Packages/FoxCore
```
