# Choose the app a live session opens on

Accepted 2026-12-16. Eleven apps ran on one host, and a session opened on the first provider found that served its target. Felix asked “现场现在只有一个 APP 吗？”. Which app opened could change with a restart, and nothing said so.

## Decision

An app is its project and its source: the repository's local root, or its Git origin where the provider knows no root. Every endpoint that names the same two is one app, such as its iOS and its macOS host. Two checkouts of one project are two apps.

An endpoint that names no app takes the one its package's other endpoints name. Alone, it is named by its package. A provider given with `--provider` that registers nothing is named by its url until a session of it answers its app.

Opening a session takes the app beside the target. No other app ever stands in for the one named. An open that names no app is refused with the list when more than one could serve it. A session that reconnects to a provider now showing another app is refused, never moved to that app.

`/live/targets` lists apps, each with its targets. The list of targets alone is gone, as each row of it named one app's provider without saying whose.

## In 现场

The owner chooses the app, then the platform. The app chosen last is kept in the browser and chosen again while it runs. With several apps and none chosen before, nothing is chosen for them. While the server still holds the owner's sign-in, opening another session asks for no passkey: the cookie of [0006](0006-live-control.md) already stands for it.

## Consequences

Claude, for Felix, chose the refusal over the first app found, and over the app opened last: an agent would capture another app without knowing. Undo: take the first provider again.
