# Security Policy

## Reporting a Vulnerability

If you discover a security issue (such as guest-to-host sandbox escape, memory corruption in the MMU/Virtio boundary, or credential exposure), **do not open a public GitHub issue**. Instead, report it privately via GitHub Security Advisories for this repository.

## Secret & Credential Hygiene

This repository is public and open source. Maintainers and contributors must ensure:

- Signing certificates (`.p12`), provisioning profiles (`.mobileprovision`), and Apple Team IDs are **never** committed to Git or workflow logs.
- CI signing runs exclusively through encrypted GitHub Actions Secrets on ephemeral keychains.
- Guest `data.img`, ADB private keys, and browser profiles stay strictly on the user's device and are never included in releases or logs.
