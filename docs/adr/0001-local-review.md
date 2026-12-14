# Keep screenshots and reviews together

Superseded in part by 0011: the images are files beside the store, not blobs in it.

A screenshot can outlive its build directory. The native command validates the batch and stores PNG blobs by digest alongside version metadata in one SQLite transaction. Matching the current digest leaves the revision unchanged. A return to an earlier image creates a new revision that shares the bytes.

A single file simplifies backup and rollback at the cost of a larger database. Reviews refer to immutable version IDs so a new build starts with a clean review.

The CLI and the loopback Moonback server use the same MoonBit service. Warren embeds the Rabbita client at release time. This keeps the browser independent of the source tree and leaves cross-device access to Rex.
