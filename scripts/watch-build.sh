#!/usr/bin/env bash
set -euo pipefail

BRANCH=$(git rev-parse --abbrev-ref HEAD)

COMMIT=$(git rev-parse HEAD)
REPO=$(git remote get-url origin | sed -E 's#(\.git)?/?$##; s#^.*[:/]([^/]+/[^/]+)$#\1#')

echo "Finding build run for $COMMIT on branch '$BRANCH'..."
RUN_ID=$(gh run list -R "$REPO" --workflow=build-branch.yml --branch="$BRANCH" --commit="$COMMIT" --limit=1 --json databaseId --jq '.[0].databaseId // empty')

if [ -z "$RUN_ID" ]; then
  echo "No workflow runs found for $COMMIT on branch '$BRANCH'."
  exit 1
fi

echo "Watching run $RUN_ID..."
gh run watch -R "$REPO" "$RUN_ID"

STATUS=$(gh run view -R "$REPO" "$RUN_ID" --json conclusion --jq '.conclusion')
if [ "$STATUS" != "success" ]; then
  echo "Build failed (status: $STATUS)."
  echo "Download reports with: gh run download -R $REPO $RUN_ID -n reports"
  exit 1
fi

echo "Downloading bitstream and reports..."
SAFE_BRANCH=$(printf '%s' "$BRANCH" | sed 's#[^A-Za-z0-9._-]#-#g')
mkdir -p build_output
STAGE=$(mktemp -d build_output/download.XXXXXXXX)
trap 'rm -rf "$STAGE"' EXIT
gh run download -R "$REPO" "$RUN_ID" -n "package-$SAFE_BRANCH" -D "$STAGE"
unzip -p "$STAGE"/fsegouin.GBATranslate_*.zip Cores/fsegouin.GBATranslate/bitstream.rbf_r > "$STAGE/bitstream.rbf_r"
test -s "$STAGE/bitstream.rbf_r"
rm -rf build_output/ci-reports
mv "$STAGE/bitstream.rbf_r" build_output/bitstream.rbf_r
gh run download -R "$REPO" "$RUN_ID" -n reports -D build_output/ci-reports || echo "Reports unavailable."

echo "Done! Bitstream at build_output/bitstream.rbf_r"
