#!/usr/bin/env python3
"""Generate THIRD_PARTY_NOTICES from Tools/manifest.json."""

import json
import os
import sys

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
manifest_path = os.path.join(root, "Tools", "manifest.json")

with open(manifest_path, "r", encoding="utf-8") as handle:
    manifest = json.load(handle)

print("Penguin — Third-Party Notices")
print("=============================")
print()
print("Penguin is a separate front end. It invokes the tools below as separate")
print("executables and does not incorporate their source code into Penguin itself.")
print()
for key, artifact in manifest.get("artifacts", {}).items():
    name = artifact.get("id", key)
    version = artifact.get("version", "")
    print(f"{name} {version}")
    print("-" * (len(name) + len(version) + 1))
    print(f"License:  {artifact.get('license', 'see project')}")
    print(f"Homepage: {artifact.get('homepage', '')}")
    if artifact.get("licenseURL"):
        print(f"License text: {artifact['licenseURL']}")
    notes = artifact.get("notes")
    if notes:
        print()
        print(notes)
    print()
print("Swift, SwiftUI, AppKit, and other Apple frameworks are provided by macOS")
print("under Apple's software license agreements.")
print()
print("Penguin itself is licensed AGPL-3.0-or-later. See LICENSE.txt.")
