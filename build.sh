#!/usr/bin/env bash
set -euo pipefail

test "$(go env GOVERSION)" = go1.25.5
export CGO_ENABLED=0 GOOS=linux GOPROXY=off GOSUMDB=off GOTOOLCHAIN=local
mkdir -p dist
for arch in amd64 arm64; do
  GOARCH="$arch" go build -trimpath -buildvcs=false     -o "dist/fixture-linux-$arch" fixture.go
done
cd dist
sha256sum fixture-linux-amd64 fixture-linux-arm64 > SHA256SUMS
sha256sum -c SHA256SUMS
