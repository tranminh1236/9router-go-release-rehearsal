# 9Router Go release rehearsal

This sandbox exercises GitHub immutable releases and build provenance for a synthetic Go fixture.
The fixture prints a fixed message. The workflow builds Linux amd64 and arm64, signs SLSA build
provenance, checks assets in a draft, publishes an immutable prerelease, and repeats the publisher
to compare release and asset identities. A fresh hosted runner downloads and verifies the release.

The release tag is `v0.0.0-rehearsal.1`. Run the workflow on the same commit to repeat the
verification for that tag.
