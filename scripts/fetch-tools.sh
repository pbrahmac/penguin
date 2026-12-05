#!/bin/bash
# Fetch and install the pinned third-party tools described by Tools/manifest.json.
# Binaries are build inputs and are intentionally not committed (see .gitignore).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT/Tools/manifest.json"
TOOLS="$ROOT/Tools"
CACHE="$TOOLS/.cache"
mkdir -p "$CACHE"

if [[ ! -f "$MANIFEST" ]]; then
  echo "error: missing $MANIFEST" >&2
  exit 1
fi

if ! command -v plutil >/dev/null 2>&1; then
  echo "error: plutil is required to read the manifest" >&2
  exit 1
fi

sha256() {
  shasum -a 256 "$1" | awk '{print $1}'
}

# plutil cannot list dictionary keys directly, so read the known artifact list.
# Keep this list in sync with manifest.json.
ARTIFACTS=(ytDlp ffmpeg ffprobe jsRuntime)

for key in "${ARTIFACTS[@]}"; do
  id=$(plutil -extract "artifacts.$key.id" raw -o - "$MANIFEST")
  version=$(plutil -extract "artifacts.$key.version" raw -o - "$MANIFEST")
  url=$(plutil -extract "artifacts.$key.url" raw -o - "$MANIFEST")
  expected=$(plutil -extract "artifacts.$key.sha256" raw -o - "$MANIFEST")
  archive=$(plutil -extract "artifacts.$key.archive" raw -o - "$MANIFEST")
  install_dir=$(plutil -extract "artifacts.$key.installDirectory" raw -o - "$MANIFEST" 2>/dev/null || true)
  install_file=$(plutil -extract "artifacts.$key.installFile" raw -o - "$MANIFEST" 2>/dev/null || true)
  member=$(plutil -extract "artifacts.$key.archiveMember" raw -o - "$MANIFEST" 2>/dev/null || true)

  if [[ "$install_dir" == /* || "$install_file" == /* ]]; then
    echo "error: manifest path for $id must be relative" >&2
    exit 1
  fi

  if [[ -n "$install_dir" ]]; then
    target="$TOOLS/$install_dir"
    marker="$target/$member"
    # Multi-file trees are considered installed when the directory exists.
    if [[ -d "$target" ]]; then
      echo "✓ $id $version already installed ($target)"
      continue
    fi
  else
    target="$TOOLS/$install_file"
    if [[ -x "$target" ]]; then
      echo "✓ $id $version already installed ($target)"
      continue
    fi
  fi

  archive_path="$CACHE/$(basename "$url")"
  if [[ ! -f "$archive_path" ]] || [[ "$(sha256 "$archive_path")" != "$expected" ]]; then
    echo "↓ downloading $id $version"
    curl -fL --retry 3 --connect-timeout 20 -o "$archive_path.part" "$url"
    actual=$(sha256 "$archive_path.part")
    if [[ "$actual" != "$expected" ]]; then
      echo "error: checksum mismatch for $id" >&2
      echo "  expected $expected" >&2
      echo "  actual   $actual" >&2
      rm -f "$archive_path.part"
      exit 1
    fi
    mv "$archive_path.part" "$archive_path"
  else
    echo "✓ cached $id $version"
  fi

  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  case "$archive" in
    zip)
      /usr/bin/ditto -x -k "$archive_path" "$work"
      ;;
    *)
      echo "error: unsupported archive type '$archive' for $id" >&2
      exit 1
      ;;
  esac

  if [[ -n "$install_dir" ]]; then
    rm -rf "$target"
    mkdir -p "$(dirname "$target")"
    mv "$work" "$target"
    # The yt-dlp onedir tree contains executables that need the exec bit.
    chmod -R u+rwX "$target"
    chmod +x "$target/${member:-yt-dlp_macos}" 2>/dev/null || true
  else
    mkdir -p "$(dirname "$target")"
    src="$work/${member:?manifest is missing archiveMember for $id}"
    if [[ ! -f "$src" ]]; then
      echo "error: archive for $id does not contain $member" >&2
      exit 1
    fi
    cp "$src" "$target"
    chmod +x "$target"
  fi
  echo "✓ installed $id $version"
done

echo
echo "Tools are installed under $TOOLS. Run scripts/verify-tools.sh to validate."
