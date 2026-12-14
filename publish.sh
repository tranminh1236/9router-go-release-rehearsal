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
if [[ -n "${RESUME_RELEASE_ID:-}" ]]; then
  [[ "$RESUME_RELEASE_ID" =~ ^[0-9]+$ ]]
  release="$(gh api "$releases/$RESUME_RELEASE_ID")"
else
  release="$(gh api --paginate --slurp "$releases?per_page=100" |
    jq -c --arg tag "$REHEARSAL_TAG" 'add | map(select(.tag_name == $tag)) |
      if length > 1 then error("duplicate releases") else .[0] end')"
  if [[ "$release" == null ]]; then
    release="$(gh api --method POST "$releases" \
      -f "tag_name=$REHEARSAL_TAG" -f "target_commitish=$SOURCE_SHA" \
      -f 'name=Synthetic immutable release rehearsal' \
      -f 'body=GitHub release rehearsal using a synthetic Go fixture.' \
      -F draft=true -F prerelease=true -f make_latest=false)"
  fi
fi
release_id="$(jq -er --arg tag "$REHEARSAL_TAG" 'select(.tag_name == $tag) | .id' <<< "$release")"

if [[ "$(jq -r .draft <<< "$release")" == true ]]; then
  echo "Preparing draft release $release_id" >&2
  jq -e --arg sha "$SOURCE_SHA" '.draft and .prerelease and .target_commitish == $sha'     <<< "$release" > /dev/null
  jq -e --argjson expected "$expected_assets" '
    all(.assets[]; . as $asset |
      $asset.state == "uploaded" and
      any($expected[]; .name == $asset.name and .digest == $asset.digest))
  ' <<< "$release" > /dev/null
  for file in "${files[@]}"; do
    if ! jq -e --arg name "$file" 'any(.assets[]; .name == $name)' <<< "$release" > /dev/null; then
      curl --fail-with-body --silent --show-error \
        --header "Authorization: Bearer $GH_TOKEN" \
        --header 'Content-Type: application/octet-stream' \
        --data-binary "@$file" \
        "https://uploads.github.com/repos/$GH_REPO/releases/$release_id/assets?name=$file" |
        jq -e --arg name "$file" --argjson expected "$expected_assets" '
          .state == "uploaded" and .name == $name and
          (.digest as $digest | any($expected[]; .name == $name and .digest == $digest))
        ' > /dev/null
      echo "Uploaded and checked $file" >&2
    fi
  done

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
  gh api --method PATCH "$releases/$release_id" -F draft=false -f make_latest=false -f "tag_name=$REHEARSAL_TAG" |
    jq -e '.immutable and (.draft | not)' > /dev/null
  echo "Published immutable release $release_id" >&2
else
  echo 'Verifying existing published release' >&2
fi

release="$(gh api "$releases/$release_id")"
tag="$(gh api "$tag_ref")"
jq -e --arg sha "$SOURCE_SHA" '.object.type == "commit" and .object.sha == $sha'   <<< "$tag" > /dev/null
jq -ce --arg sha "$SOURCE_SHA" --argjson expected "$expected_assets" '
  select((.draft | not) and .immutable and .prerelease and
    (([.assets[] | {name,digest}] | sort_by(.name)) == $expected) and
    all(.assets[]; .state == "uploaded")) |
  {id, html_url, tag_name, source_sha: $sha, immutable,
    assets: ([.assets[] | {id,name,digest}] | sort_by(.name))}
' <<< "$release"
