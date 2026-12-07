#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Fetch and extract prebuilt GPL-2.0-or-later iOS device runtime frameworks
from imxieyi/Kernarium's andarium-1.2 release."""

from __future__ import annotations

import pathlib
import shutil
import tempfile
import urllib.request
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
VENDOR_DIR = ROOT / "App" / "Vendor" / "DeviceFrameworks"

ANDARIUM_IPA_URL = (
    "https://github.com/imxieyi/Kernarium/releases/download/"
    "andarium-1.2/Andarium-1.2-19.ipa"
)

REQUIRED_FRAMEWORKS = (
    "KRuntime_Android_6_18_4K.framework",
    "UmlArm64Aot.framework",
    "KosmicKrisp.framework",
    "MesaEGL.framework",
    "MesaGallium.framework",
)


def is_cached_and_valid() -> bool:
    for fw in REQUIRED_FRAMEWORKS:
        binary_name = fw[:-len(".framework")]
        binary_path = VENDOR_DIR / fw / binary_name
        if not binary_path.is_file():
            return False
        if binary_path.read_bytes()[:4] != b"\xcf\xfa\xed\xfe":
            return False
    return True


def main() -> int:
    if is_cached_and_valid():
        print(f"Using cached Kernarium device frameworks in {VENDOR_DIR}")
        return 0

    VENDOR_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="kernarium-ipa-") as tmp:
        ipa_path = pathlib.Path(tmp) / "Andarium-1.2-19.ipa"
        print(f"Downloading {ANDARIUM_IPA_URL} ...")
        urllib.request.urlretrieve(ANDARIUM_IPA_URL, ipa_path)

        prefix = "Payload/Andarium.app/Frameworks/"
        with zipfile.ZipFile(ipa_path, "r") as zf:
            members = zf.namelist()
            for fw in REQUIRED_FRAMEWORKS:
                fw_prefix = f"{prefix}{fw}/"
                fw_members = [m for m in members if m.startswith(fw_prefix)]
                if not fw_members:
                    raise RuntimeError(f"Missing {fw} inside Andarium-1.2-19.ipa")

                dest_fw = VENDOR_DIR / fw
                if dest_fw.exists():
                    shutil.rmtree(dest_fw)

                for member in fw_members:
                    rel = member[len(prefix):]
                    if "/_CodeSignature/" in rel or rel.endswith("/_CodeSignature"):
                        continue
                    out_path = VENDOR_DIR / rel
                    if member.endswith("/"):
                        out_path.mkdir(parents=True, exist_ok=True)
                    else:
                        out_path.parent.mkdir(parents=True, exist_ok=True)
                        with zf.open(member) as src, out_path.open("wb") as dst:
                            shutil.copyfileobj(src, dst)

    if not is_cached_and_valid():
        raise RuntimeError("Extracted frameworks failed ARM64 Mach-O validation.")

    for fw in REQUIRED_FRAMEWORKS:
        binary_name = fw[:-len(".framework")]
        size_mb = (VENDOR_DIR / fw / binary_name).stat().st_size / (1024 * 1024)
        print(f"Verified {fw} ({size_mb:.2f} MiB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
