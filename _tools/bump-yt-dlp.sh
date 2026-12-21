#!/bin/bash
# Check for a newer yt-dlp release and update Tools/manifest.json.
#
# Usage:
#   _tools/bump-yt-dlp.sh            # check and print the proposed change
#   _tools/bump-yt-dlp.sh --apply    # write the manifest and run the tests
#   _tools/bump-yt-dlp.sh --apply --skip-tests
#
# CI runs this on a schedule and opens a pull request when it changes anything.
# The canary test (PENGUIN_REAL_DOWNLOAD=1) is part of the normal test run only
# when explicitly enabled; CI sets it to catch output-template drift.
#
# Set GH_TOKEN or GITHUB_TOKEN to authenticate the GitHub API request and avoid
# the low unauthenticated rate limit on shared CI runner IPs.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT/Tools/manifest.json"
APPLY=0
RUN_TESTS=1

for arg in "$@"; do
  case "$arg" in
    --apply) APPLY=1 ;;
    --skip-tests) RUN_TESTS=0 ;;
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

API_URL="https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest"
TOKEN="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
echo "▸ Asking GitHub for the latest yt-dlp release"
if [[ -n "$TOKEN" ]]; then
  CURL_ARGS=(-fsSL --retry 3 -H 'Accept: application/vnd.github+json' -H "Authorization: Bearer $TOKEN")
else
  CURL_ARGS=(-fsSL --retry 3 -H 'Accept: application/vnd.github+json')
fi
if ! RELEASE_JSON="$(curl "${CURL_ARGS[@]}" "$API_URL")"; then
  echo "error: could not fetch the latest yt-dlp release from the GitHub API." >&2
  echo "       If this is a 403, set GH_TOKEN to authenticate and avoid rate limits." >&2
  exit 1
fi
TAG="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["tag_name"])' <<<"$RELEASE_JSON")"
ASSET_URL="$(python3 -c '
import json, sys
release = json.load(sys.stdin)
for asset in release.get("assets", []):
    if asset["name"] == "yt-dlp_macos.zip":
        print(asset["browser_download_url"])
        break
else:
    raise SystemExit("yt-dlp_macos.zip not found in the release")
' <<<"$RELEASE_JSON")"

CURRENT="$(python3 -c '
import json, sys
print(json.load(open(sys.argv[1]))["artifacts"]["ytDlp"]["version"])
' "$MANIFEST")"

if [[ "$TAG" == "$CURRENT" ]]; then
  echo "✓ yt-dlp is current at $CURRENT"
  exit 0
fi

echo "  current: $CURRENT"
echo "  latest:  $TAG"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
echo "▸ Downloading $ASSET_URL"
curl -fsSL --retry 3 "$ASSET_URL" -o "$TMP/yt-dlp_macos.zip"
SHA="$(shasum -a 256 "$TMP/yt-dlp_macos.zip" | awk '{print $1}')"

python3 - "$MANIFEST" "$TAG" "$ASSET_URL" "$SHA" "$APPLY" <<'PY'
import json
import sys

path, version, url, sha, apply_flag = sys.argv[1:6]
with open(path, "r", encoding="utf-8") as handle:
    manifest = json.load(handle)

artifact = manifest["artifacts"]["ytDlp"]
artifact["version"] = version
artifact["url"] = url
artifact["sha256"] = sha

rendered = json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"
if apply_flag != "1":
    print()
    print(f"Would update ytDlp to {version}")
    print(f"  url:    {url}")
    print(f"  sha256: {sha}")
    print()
    print("Re-run with --apply to write the manifest.")
    raise SystemExit(0)

with open(path, "w", encoding="utf-8") as handle:
    handle.write(rendered)
print(f"Updated {path} to yt-dlp {version}")
PY

if [[ "$APPLY" -ne 1 ]]; then
  exit 0
fi

if [[ "$RUN_TESTS" -eq 1 ]]; then
  echo "▸ Verifying the new toolchain"
  "$ROOT/_tools/fetch-tools.sh"
  "$ROOT/_tools/verify-tools.sh"
  ( cd "$ROOT" && swift build && swift test )
  echo "▸ Running the real-download canary"
  ( cd "$ROOT" && PENGUIN_REAL_DOWNLOAD=1 swift test --filter RealDownloadCanary )
fi

echo "✓ yt-dlp bumped to $TAG"
echo "  Commit Tools/manifest.json together with the tested lockfile changes."
