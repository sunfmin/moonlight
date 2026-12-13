# Bind each version and visual approval to its target's own host

Accepted 2026-12-13. Felix, control session: “如果做 iOS 的话，一定要用 iOS host.如果做 Mac 的话，用 Mac 的 host。” The target platform picks the host at every stage, development included. A missing host stops that target with what to connect, and nothing falls back to another host, a simulator or a virtual machine.

The rule is the [protocol's target and runtime decision](https://github.com/sunfmin/moonlight-protocol/blob/main/docs/adr/0006-target-and-runtime.md), profile 1.2, the one wire definition. Its producer is [tide-xcode's native host](https://github.com/sunfmin/tide-xcode/blob/main/docs/adr/0007-native-host.md), which records its own target-to-host decision beside it.

## Sessions

`serve` takes a `--provider` per host. A session for a target opens on the provider whose runtime satisfies it, on device of that family. Else none opens: `target-unavailable`, with the runtimes there are and what to connect. An iOS app on a Mac, in compatibility mode, never serves an iPhone. A session keeps its target; a Select naming another is refused as `target-switch`.

## Versions

A version keeps the state its frame was drawn at, with its observation and target. Ingest takes the profile's Capture as a shot, offline as well as live. Moonlight judges it once, by the profile's rule, against the PNG's own size and digest. The result is its eligibility. A PNG alone, and every older version, has unknown provenance.

Equal pixels prove nothing about where they were drawn. Another runtime's capture, or one with other evidence, is a version of its own. A subject's current version is its latest eligible one.

## Verdicts

A visual subject names its target, and its statement names the runtime that rendered the version. About a subject without a target, or an ineligible version, the service takes no proposal, verdict or request, so a forged one is refused too. Requests kept before targets stay, answered as superseded.

A flow subject names the target its trot-cli ledger binds it to. A flow request or verdict counts only while that binding holds and the flow's last replay record names that target and a device runtime of its family. Else a request is superseded, or refused, with what to do: bind the flow with `trot-cli explore --target` and replay it on its target's host. A changed target reopens earlier verdicts. Older flow requests and verdicts stay as history. Flow approvals otherwise keep their scope (ADR 0004).

Old images stay as history, labelled as unable to approve. The studio compares a version beside any rendering of its screen, scenario and variant, each plate saying where it was drawn.

## Consequences

Codex, for Felix, kept old images as history only. Migrating old verdicts by PNG would treat equal pixels as proof of origin. Undo: restore the old history view with new mobile approvals disabled.

Amended by [0008](0008-compatibility-opt-in.md): a target its owner opts in to compatibility is served by an iOS app on a Mac.
