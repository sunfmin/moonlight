# Moonlight

Review local screenshots with your team or agent. Submit named PNG files, open the journal in your browser, and pin notes to a specific version. The command line reads those notes and records replies. The SQLite store keeps the notes and replies, the images sit beside it. A screen for an iPhone, an iPad or a Mac is approved only from a capture on that platform's own host. Other images stay as history. Ingest connects Git screenshots to local Factorium. Check the destination before submitting a note. Use `moonlight unbind Atlas` to keep new notes local.

## Start a review

Run `moonlight help all` for the full workflow and JSON conventions. For a first look with an existing screenshot, run these commands in its directory.

```sh
moonlight ingest Atlas --shot Map=map.png
moonlight service install
```

Open http://localhost:47127. launchd keeps it there across logins, crashes and upgrades; `moonlight service remove` ends it. To review from another device, follow `moonlight serve --help` for Rex forwarding. Anyone with access to the forwarded port can review the library.

## Develop

`scripts/moon-path` selects the compiler. Run `packaging/release.sh dry _build/packaged` on Apple Silicon for a standalone development executable. The release script installs pinned Warren locally and embeds the browser assets. Run `./gate.sh` with Node 22.13 or later, and npm for the packaged browser checks, which install the Chromium Playwright pins. Test pictures use synthetic data.
