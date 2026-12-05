#!/bin/bash
# Tag a release and move the `latest` tag to the same commit.
#
# Usage:
#   ./scripts/tag-release.sh 0.1.1
#
# Creates the annotated semver tag (v0.1.1) and force-updates the shared
# `latest` tag, which always points at the newest published release. Run this
# from `main` after the release builds have been committed and pushed.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-}"
if [[ -z "$VERSION" ]]; then
  echo "Usage: $0 <version>  # e.g. $0 0.1.1" >&2
  exit 1
fi
VERSION="${VERSION#v}"
TAG="v$VERSION"

if ! git diff --quiet || ! git diff --cached --quiet; then
  echo "The working tree has uncommitted changes. Commit them first." >&2
  exit 1
fi

BRANCH=$(git rev-parse --abbrev-ref HEAD)
if [[ "$BRANCH" != "main" ]]; then
  echo "Release tags are created from main, not $BRANCH." >&2
  exit 1
fi

if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  echo "Tag $TAG already exists." >&2
  exit 1
fi

if ! git rev-parse -q --verify "@{upstream}" >/dev/null; then
  echo "main has no upstream; push it first." >&2
  exit 1
fi

if [[ "$(git rev-parse HEAD)" != "$(git rev-parse '@{upstream}')" ]]; then
  echo "main is not in sync with its upstream. Push or pull first." >&2
  exit 1
fi

git tag -a "$TAG" -m "Penguin $VERSION"
git tag -fa latest -m "Latest Penguin release ($VERSION)" "$TAG^{}" >/dev/null

git push origin "$TAG"
git push origin latest --force

echo
echo "✓ Pushed $TAG and moved latest to $(git rev-parse --short "$TAG")"
echo "  Next: gh release create $TAG ... --latest"
