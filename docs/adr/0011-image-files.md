# Images are files beside the store, and the studio reads a project when it is opened

Accepted 2026-12-14. Supersedes 0001's PNG blobs in SQLite. The store had grown to 208 MB of PNGs, and through a Rex forward the studio was slow: its grid fetched every original (25 MB for one 96-shot project) and `/library` sent all 827 versions on every poll. Felix settled each choice in a grilling session.

## Files, not rows

An original is kept content-addressed beside the store: `<dir of --db>/images/<first 2 hex>/<sha256>.png`. A store elsewhere has images of its own. Each is written to a temporary file and renamed into place before its version commits; a file already there with that digest is reused. `versions.digest` stays the key, and the `images` table goes.

Ingest decodes each PNG to validate it, and from that decode writes one thumbnail 480 px wide to `<dir>/thumbs/<2 hex>/<sha256>.w480.png`. A missing thumbnail is made on its first request, so deleting `thumbs/` or changing the size is never a migration.

## Originals are verified when read

Agents can write this directory, and a verdict signs its subject's digest (0005). Each original served at `/image/<digest>`, written by `moonlight image` or `annotation --png`, or proposed for a verdict over has its SHA-256 recomputed: a missing or changed file is refused `bad_image`, naming the version and the file, never served. A thumbnail is a preview and is not verified.

## No migration

The owner emptied the store before this change. A store that still has image rows is refused `store_has_images` and left as it was, never converted.

## The studio reads less

`/library` answers the projects, each with one cover, and only the versions a list shows across projects: each cover, each favourite, each with a note or a discussion. A project's versions are read with `/library?project=<name>`, or `?version=<id>` for a link, when it or one of them is opened. Lists and strips show `/thumb/<digest>` with `loading="lazy"`; only an opened version reads its original. Both answers are `immutable`, as the URL is the digest. `moonlight feedback` still answers every version.
