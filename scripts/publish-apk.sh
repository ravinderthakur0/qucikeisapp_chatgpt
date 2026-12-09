#!/usr/bin/env bash
set -euo pipefail

repo="$GITHUB_REPOSITORY"
current="$(gh api "repos/$repo/git/ref/heads/main" --jq '.object.sha')"
if [[ "$current" != "$GITHUB_SHA" ]]; then
  echo "Main advanced during this run. The current main run will publish its verified APK."
  exit 0
fi

tag="apk-$GITHUB_RUN_NUMBER"
state="$(gh release view "$tag" --repo "$repo" --json isDraft --jq .isDraft 2>/dev/null || true)"
if [[ "$state" == false ]]; then
  echo "Release $tag was already published."
  exit 0
fi

if [[ -z "$state" ]]; then
  run_url="$GITHUB_SERVER_URL/$repo/actions/runs/$GITHUB_RUN_ID"
  {
    printf 'Signed Android APK for commit `%s`.\n\n' "$GITHUB_SHA"
    printf 'Android, backend policy and Firestore checks passed.\n\n'
    printf '[Build and test history](%s)\n' "$run_url"
  } > release-output/release-notes.md
  gh release create "$tag" --repo "$repo" --target "$GITHUB_SHA" --draft \
    --title "Quickies APK build $GITHUB_RUN_NUMBER" --notes-file release-output/release-notes.md
fi

gh release upload "$tag" --repo "$repo" --clobber \
  release-output/Quickies.apk release-output/Quickies.apk.sha256 release-output/verification.zip
gh release edit "$tag" --repo "$repo" --draft=false --latest
