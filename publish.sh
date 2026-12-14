#!/usr/bin/env bash
set -euo pipefail

cd dist
sha256sum -c SHA256SUMS >&2
files=(fixture-linux-amd64 fixture-linux-arm64 SHA256SUMS)
expected_assets="$(sha256sum "${files[@]}" | jq -Rsc '
  split("\n") | map(select(length > 0) | split("  ") |
  {name: .[1], digest: ("sha256:" + .[0])}) | sort_by(.name)')"

releases="repos/$GH_REPO/releases"
tag_ref="repos/$GH_REPO/git/ref/tags/$REHEARSAL_TAG"
release="$(gh api --paginate --slurp "$releases?per_page=100" |
  jq -c --arg tag "$REHEARSAL_TAG" 'add | map(select(.tag_name == $tag)) |
    if length > 1 then error("duplicate releases") else .[0] end')"

if [[ "$release" == null ]]; then
  gh release create "$REHEARSAL_TAG" --draft --prerelease --latest=false     --target "$SOURCE_SHA" --title 'Synthetic immutable release rehearsal'     --notes 'GitHub release rehearsal using a synthetic Go fixture.' >&2
fi

if [[ "$release" == null || "$(jq -r .draft <<< "$release")" == true ]]; then
  if [[ "$release" == null ]]; then
    release="$(gh api --paginate --slurp "$releases?per_page=100" |
      jq -ce --arg tag "$REHEARSAL_TAG" 'add | map(select(.tag_name == $tag)) |
        if length == 1 then .[0] else error("expected one draft") end')"
  fi
  jq -e --arg sha "$SOURCE_SHA" '.draft and .prerelease and .target_commitish == $sha'     <<< "$release" > /dev/null
  jq -e --argjson expected "$expected_assets" '
    all(.assets[]; . as $asset |
      $asset.state == "uploaded" and
      any($expected[]; .name == $asset.name and .digest == $asset.digest))
  ' <<< "$release" > /dev/null
  for file in "${files[@]}"; do
    if ! jq -e --arg name "$file" 'any(.assets[]; .name == $name)' <<< "$release" > /dev/null; then
      gh release upload "$REHEARSAL_TAG" "$file" >&2
    fi
  done

  release_id="$(jq -r .id <<< "$release")"
  release="$(gh api "$releases/$release_id")"
  jq -e --argjson expected "$expected_assets" '
    .draft and (([.assets[] | {name,digest}] | sort_by(.name)) == $expected)
  ' <<< "$release" > /dev/null

  tag_sha="$(git ls-remote --refs "https://github.com/$GH_REPO.git" "refs/tags/$REHEARSAL_TAG" | cut -f1)"
  if [[ -z "$tag_sha" ]]; then
    gh api -X POST "repos/$GH_REPO/git/refs"       -f "ref=refs/tags/$REHEARSAL_TAG" -f "sha=$SOURCE_SHA" > /dev/null
  fi
  gh api "$tag_ref" --jq '.object | select(.type == "commit") | .sha' |
    grep -Fx "$SOURCE_SHA" > /dev/null
  gh release edit "$REHEARSAL_TAG" --draft=false --latest=false --verify-tag >&2
else
  echo 'Verifying existing published release' >&2
fi

release="$(gh api "$releases/tags/$REHEARSAL_TAG")"
tag="$(gh api "$tag_ref")"
jq -e --arg sha "$SOURCE_SHA" '.object.type == "commit" and .object.sha == $sha'   <<< "$tag" > /dev/null
jq -ce --arg sha "$SOURCE_SHA" --argjson expected "$expected_assets" '
  select((.draft | not) and .immutable and .prerelease and
    (([.assets[] | {name,digest}] | sort_by(.name)) == $expected) and
    all(.assets[]; .state == "uploaded")) |
  {id, html_url, tag_name, source_sha: $sha, immutable,
    assets: ([.assets[] | {id,name,digest}] | sort_by(.name))}
' <<< "$release"
