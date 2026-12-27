# Release Moonlight with sendoff

Accepted 2026-12-28. The release rule is “only when the owner asks for a release, `sendoff plan moonlight`, review, then `sendoff run <plan id>`.” Review the commits, version, order and any refusals. Resume an interrupted release with the same plan id.

Two workflows use the same tag. Removing it after a failed tap run could interrupt the other build or leave published archives without their tag. sendoff records the release in progress and checks both workflows before removing an unpublished tag.

The gate runs `sendoff check`. It calls `packaging/release.sh build vX.Y.Z OUT` just as the tap does. The build stamps the tag version without editing `moon.mod`. The tap signs and notarizes the macOS arm64 binary, then publishes it with the formula.

The tag starts Moonlight's [release workflow](../../.github/workflows/release.yml). It publishes Linux and Windows archives with `SHA256SUMS`. sendoff can report a failed source build while waiting for a tap runner. Check the `release vX.Y.Z` run in GitHub Actions too, since the Mac release can succeed independently.
