# A live selection is handed to the owner's agent, and its discussion is kept

Accepted 2026-12-14. Amends 0004's "a new version reopens" for live captures. Felix wanted to keep asking about a part of the screen: "a selection on the live frame should also serve as a reference", pasted into his own agent, with feedback "a separate action". He settled each question in two grilling rounds: copy and feedback "both", copy the default; the picture "the version in moonlight plus a command, so the picture has one home"; the agent on "same machine only"; captures "history"; and for what the agent writes back, "都按推荐".

## Copying a context

A selection on the frozen frame, points and boxes, offers «复制上下文», the default on Enter, beside «发反馈» (0009's «发送»). Both capture the frame once and share that version: `POST /live/:id/context {"frame", "version", "marks"}` answers the version, and `annotate` takes it back as `version`. The context is Markdown for an agent: the project, the source's origin, local root and commit, the scene and variant, the target and runtime, each mark in scene points and fractions with the controls it hits (label, semantic ID, traits), the version, and a `moonlight image` command that draws the marks.

`moonlight image <version> --out <file>` writes the version's PNG, with each `--box` and `--point` drawn and numbered, on demand: nothing drawn is stored. It reads the store, so the agent runs on the machine Moonlight runs on (0002).

## Live captures are history

A version captured for feedback or for a context has eligibility `live-capture`. It is never its screen's current version, never approved, and it reopens no approval: an ingest of approved pixels after it still finds the approved version. A live frame after actions is not the scenario's defined state. Versions meant for approval come through ingest.

## Discussions

«复制上下文» also opens a discussion pinned to the selection on that version, never delivered. Agents append entries with `moonlight discuss`: a summary, a proposal, a decision (what the owner chose, which proposal, why) or a change, which carries its commit and may name a version captured after it. Each records its time, its agent and, when given, the agent's session reference; nothing of the session is copied in. The context asks for one entry per proposal, decision and commit, and a summary at the end, not one per message.

A decision entry shows as «Agent 记录»: the agent's report of the owner's words, never a verdict, which stays passkey-signed (0005). The studio draws a version's discussions and opens each timeline, a change's after-version beside its before; 反馈 lists them under «讨论». `moonlight forward` turns a discussion into a note delivered as any other (0002), and its entry points at it.
