# Hold each live session by its own token, and the owner's by the passkey

Accepted 2026-12-13. Felix asked to “scope capabilities and requests to a session”, “prevent agent/observer clients from issuing owner actions” and “avoid unrestricted proxying”. Agents run on the host as the same user as Moonlight.

## Decision

Each `moonlight serve --provider` names a scene provider of the Moonlight Protocol profile, on loopback only, one per host (ADR 0007). Moonlight forwards a fixed set of the profile's commands to it, each for one session. No route forwards a URL, a path or a command that a caller names.

Opening a session answers a random token. Every call on the session carries that token, and the token opens only its own session. The owner opens a session after signing in: the owner's passkey signs a one-time nonce, as a verdict's statement is signed in ADR 0005. The browser then holds an HttpOnly cookie that lives only as long as this server runs. The owner's session needs both its token and that cookie, so an agent that reads a token still cannot act in the owner's session. Only the owner lists the sessions.

Nothing of a session is stored. A frame lives in the browser tab until a capture makes it a version. The actions live until the recording is handed to trot-cli as the profile's ActionRecords. Text typed into a secure control never enters a recording.

A provider that loses the session, by a restart or by closing it, gets a new session. That session starts at the scenario and variant shown before, and Moonlight says once that the scene's state was lost. Moonlight restores no input. When Moonlight itself restarts, the page goes on as [0017](0017-one-service.md) says.

Scrolling joins the fixed set once the profile defines it (profile 1.1, its ADR 0005): `POST /live/:id/act {"kind": "scroll", "semanticId" or "x" and "y", "dx", "dy"}` scrolls the scroll container under that control or point, by whole scene points, through the profile's wheel source with the container as origin. Its ActionRecord names the container and the deltas, and is kept in the recording like any other. In the browser, [0009](0009-live-annotation.md) supersedes how the wheel scrolled: the wheel over the frame only pans it, and the console scrolls each scroll container.
