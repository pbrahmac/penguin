#!/usr/bin/env python3
"""Generate Sources/Penguin/Resources/Localizable.xcstrings.

SwiftPM does not run Xcode's string extraction, so this small scanner collects
literal SwiftUI/AppKit strings from the app target. Interpolated strings are
skipped: they need manual keys and should be migrated to `String(localized:)`.

Run after changing user-facing copy:

    python3 scripts/make-string-catalog.py
"""

from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "Sources" / "Penguin"
OUTPUT = SOURCE / "Resources" / "Localizable.xcstrings"

# SwiftUI constructors whose first argument is a localized string literal.
PATTERNS = [
    re.compile(r'\bText\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bButton\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bToggle\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bLabel\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bTextField\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bSecureField\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bPicker\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bSection\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\b\.help\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\b\.accessibilityLabel\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bNSLocalizedString\(\s*"((?:[^"\\]|\\.)*)"'),
    re.compile(r'\bString\(localized:\s*"((?:[^"\\]|\\.)*)"'),
]

# Developer-facing or non-copy literals that should not be localized.
SKIP = {
    "",
    "systemName",
}

strings: set[str] = set()
for path in sorted(SOURCE.rglob("*.swift")):
    text = path.read_text(encoding="utf-8")
    for pattern in PATTERNS:
        for match in pattern.finditer(text):
            value = match.group(1)
            if "\\(" in value:
                continue
            if value in SKIP:
                continue
            strings.add(value)

catalog = {
    "sourceLanguage": "en",
    "strings": {
        value: {
            "localizations": {
                "en": {
                    "stringUnit": {
                        "state": "translated",
                        "value": value,
                    }
                }
            }
        }
        for value in sorted(strings, key=str.casefold)
    },
    "version": "1.0",
}

OUTPUT.parent.mkdir(parents=True, exist_ok=True)
OUTPUT.write_text(
    json.dumps(catalog, indent=2, ensure_ascii=False, sort_keys=False) + "\n",
    encoding="utf-8",
)
print(f"Wrote {OUTPUT.relative_to(ROOT)} with {len(strings)} strings")
