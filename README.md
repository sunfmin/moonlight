# Moonlight

Review local screenshots with your team or agent. Submit named PNG files, open the journal in your browser, and pin notes to a specific version. The command line reads those notes and records replies. Moonlight keeps notes and replies in its local SQLite store and images beside it. A screen for an iPhone, an iPad or a Mac is approved only from a capture on that platform's own host. Other images stay as history. For screenshots made outside the project, give ingest `--repo /path/to/atlas` so it can find the project's Git revision and recorded flows.

## Start a review

The Mac build requires Apple silicon and macOS 14 (Sonoma) or later.

Run `moonlight help all` for the full workflow and JSON conventions. For a first look with an existing screenshot, run these commands in its directory.

```sh
moonlight ingest Atlas --shot Map=map.png
moonlight service install
```

Open http://localhost:47127. launchd keeps it there across logins, crashes and upgrades; `moonlight service remove` ends it. To review from another device, follow `moonlight serve --help` for Rex forwarding. Anyone with access to the forwarded port can review the library.

## Answer feedback

Read `moonlight feedback --project Atlas`. Inspect a note with `moonlight annotation 7 --marked marked-7.png` and reply with `moonlight handle 7 "Moved the label up"`. Use the annotation ID from feedback. The owner sees the reply on the original version. To turn a discussion into a local note, use `moonlight forward 3 "Move the label up"`.

To share work, preview `moonlight feedback --project Atlas --plan`. It prints one task per screen with unanswered notes across versions, or nothing when all are answered. From the project directory in the director's Rex pane, run the following command for a nonempty plan.

```sh
moonlight feedback --project Atlas --plan | ringmaster plan --crew 'Atlas feedback' --plan-file -
```

Moonlight never starts workers. Keep deferred work in a GitHub issue.

## Develop

`scripts/moon-path` selects the compiler. Run `packaging/release.sh dry _build/packaged` on Apple Silicon for a standalone development executable. The release script installs pinned Warren locally and embeds the browser assets. Run `./gate.sh` with Node 22.13 or later, and npm for the packaged browser checks, which install the Chromium Playwright pins. Test pictures use synthetic data and stay in `_build/renders`.

The director coordinates work with `ringmaster` in one directory on one branch, runs the gate once, and pushes the default branch when it passes. The gate uses `sendoff check` (sendoff 0.1.0 or newer) to check the macOS arm64 build and formula.

Only when the owner asks for a release, run `sendoff plan moonlight`. Review the commits, version, order and any refusals, then run `sendoff run <plan id>`. Check the `release vX.Y.Z` run in Moonlight's GitHub Actions for the Linux and Windows archives (ADR 0021).
