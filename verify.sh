#!/usr/bin/env bash
set -euo pipefail

cd "$(mktemp -d)"
gh version
gh release verify "$REHEARSAL_TAG"
gh release download "$REHEARSAL_TAG" -p fixture-linux-amd64 -p fixture-linux-arm64 -p SHA256SUMS
sha256sum -c SHA256SUMS

release="$(gh api "repos/$GH_REPO/releases/tags/$REHEARSAL_TAG")"
gh api "repos/$GH_REPO/git/ref/tags/$REHEARSAL_TAG" |
  jq -e --arg sha "$SOURCE_SHA" '.object.type == "commit" and .object.sha == $sha'
jq -e '.immutable and (.draft | not) and (.assets | length == 3)' <<< "$release"

{
  echo '### Verified assets'
  echo '~~~'
  for file in fixture-linux-amd64 fixture-linux-arm64 SHA256SUMS; do
    gh release verify-asset "$REHEARSAL_TAG" "$file"
    digest="$(sha256sum "$file" | cut -d' ' -f1)"
    jq -e --arg name "$file" --arg digest "sha256:$digest" '
      any(.assets[]; .name == $name and .digest == $digest and .state == "uploaded")
    ' <<< "$release" > /dev/null
    printf '%s  %s\n' "$digest" "$file"
  done
  echo '~~~'
} | tee -a "$GITHUB_STEP_SUMMARY"

for file in fixture-linux-amd64 fixture-linux-arm64; do
  gh attestation verify "$file" --repo "$GH_REPO" --signer-repo "$GH_REPO"     --signer-workflow "$GH_REPO/.github/workflows/rehearsal.yml"     --source-ref refs/heads/main --source-digest "$SOURCE_SHA"     --predicate-type https://slsa.dev/provenance/v1 --deny-self-hosted-runners
done
echo 'Both build attestations verified (SLSA provenance v1).' >> "$GITHUB_STEP_SUMMARY"
