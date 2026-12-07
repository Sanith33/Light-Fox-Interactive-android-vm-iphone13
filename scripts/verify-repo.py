#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Repository verification checks runnable on Windows 11, Linux, and macOS."""

from __future__ import annotations

import pathlib
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parent.parent

SOURCE_EXTENSIONS = {
    ".swift",
    ".py",
    ".sh",
    ".c",
    ".cpp",
    ".cc",
    ".h",
    ".hpp",
    ".mm",
}

ALLOWED_SPDX = {
    "GPL-2.0-or-later",
    "GPL-2.0-only",
    "Apache-2.0",
    "MIT",
    "BSD-3-Clause",
}

FORBIDDEN_FILENAMES = {".p12", ".mobileprovision", ".cer", ".key", ".pem"}

SECRET_PATTERNS = [
    re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----"),
    re.compile(r"^\s*DEVELOPMENT_TEAM\s*=\s*[A-Z0-9]{10}\s*$", re.MULTILINE),
]


def iter_tracked_files() -> list[pathlib.Path]:
    files: list[pathlib.Path] = []
    for path in ROOT.rglob("*"):
        if not path.is_file():
            continue
        rel_parts = path.relative_to(ROOT).parts
        if any(part in {".git", ".build", "build", "DerivedData", "__pycache__"} for part in rel_parts):
            continue
        files.append(path)
    return sorted(files)


def check_spdx_headers(files: list[pathlib.Path]) -> list[str]:
    errors: list[str] = []
    spdx_re = re.compile(r"SPDX-License-Identifier:\s*([A-Za-z0-9.\-+]+)")
    for path in files:
        if path.suffix not in SOURCE_EXTENSIONS:
            continue
        head = "\n".join(path.read_text(encoding="utf-8").splitlines()[:4])
        match = spdx_re.search(head)
        if not match:
            errors.append(f"Missing SPDX-License-Identifier header: {path.relative_to(ROOT)}")
            continue
        ident = match.group(1)
        if ident not in ALLOWED_SPDX:
            errors.append(f"Disallowed SPDX license '{ident}' in {path.relative_to(ROOT)}")
    return errors


def check_secrets_and_hygiene(files: list[pathlib.Path]) -> list[str]:
    errors: list[str] = []
    for path in files:
        rel = path.relative_to(ROOT)
        if path.suffix.lower() in FORBIDDEN_FILENAMES:
            errors.append(f"Forbidden key/certificate artifact in repository: {rel}")
            continue
        if path.name == "Signing.local.xcconfig":
            errors.append(f"Local signing config must not be tracked: {rel}")
            continue
        if path.suffix.lower() in {".png", ".jpg", ".icns", ".ipa"}:
            continue
        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for pattern in SECRET_PATTERNS:
            if pattern.search(text):
                errors.append(f"Potential secret/Team ID matched in {rel}")
    return errors


def check_plists_and_yaml(files: list[pathlib.Path]) -> list[str]:
    errors: list[str] = []
    for path in files:
        rel = path.relative_to(ROOT)
        if path.suffix in {".plist", ".entitlements"}:
            try:
                with path.open("rb") as handle:
                    plistlib.load(handle)
            except Exception as exc:  # noqa: BLE001
                errors.append(f"Invalid plist {rel}: {exc}")
        elif path.suffix in {".yml", ".yaml"}:
            text = path.read_text(encoding="utf-8")
            if "\t" in text:
                errors.append(f"Tab character found in YAML {rel}")
            try:
                import yaml  # type: ignore
                yaml.safe_load(text)
            except ImportError:
                pass
            except Exception as exc:  # noqa: BLE001
                errors.append(f"Invalid YAML {rel}: {exc}")
        elif path.suffix == ".xml":
            try:
                ET.parse(path)
            except Exception as exc:  # noqa: BLE001
                errors.append(f"Invalid XML {rel}: {exc}")
    return errors


def main() -> int:
    files = iter_tracked_files()
    errors: list[str] = []
    errors.extend(check_spdx_headers(files))
    errors.extend(check_secrets_and_hygiene(files))
    errors.extend(check_plists_and_yaml(files))

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(f"Verified {len(files)} repository files: SPDX headers, secret hygiene, and manifests OK.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
