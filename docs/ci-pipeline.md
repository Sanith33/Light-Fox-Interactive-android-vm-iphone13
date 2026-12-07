# Windows 11 → GitHub → Cloud macOS → iPhone 13 Pipeline

Because primary development occurs on **Windows 11 without a local Mac**, all Xcode compilation and `.ipa` packaging are automated via GitHub Actions.

## Workflow

1. **Develop on Windows 11:** Edit Swift (`FoxCore`, `FoxVM`), `App/project.yml` (XcodeGen), documentation, and Python tooling. Run `python scripts/verify-repo.py` locally before committing.
2. **Push to GitHub:**
   - **Linux job (`ubuntu-latest`):** Validates SPDX headers, secret hygiene, YAML/plist syntax, and runs `swift test --package-path Packages/FoxCore`.
   - **macOS job (`macos-26`):** Installs `xcodegen`, generates `App/FoxVM.xcodeproj`, runs iOS Simulator unit tests (`xcodebuild test`), audits installed Xcode/MetalToolchain capabilities, and exports an **unsigned `.ipa`** (`FoxVM-unsigned.ipa`).
   - **Optional Signed Build:** If repository Secrets (`BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `BUILD_PROVISION_PROFILE_BASE64`, `KEYCHAIN_PASSWORD`) are configured, imports them into an ephemeral keychain and exports a signed `.ipa`.
3. **Deploy to iPhone 13 from Windows 11:**
   - Download `FoxVM-unsigned.ipa` from GitHub Actions Artifacts (or Releases).
   - Install onto the iPhone 13 via **SideStore**, **AltStore (AltServer)**, or **Sideloadly**.
   - Optionally generate a one-time pairing file on Windows (`iDevicePair` / `iloader`) if testing optional StikDebug JIT.
