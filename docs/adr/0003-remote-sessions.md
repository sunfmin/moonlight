# Review live sessions remotely

Accepted 2026-12-13. Felix, control design session, “我想让它能支持远程访问。” and “把这份功能直接做到 moonlight 里，你觉得如何？” He chose one browser UI.

## Sessions

The existing browser UI also reviews live screens. Moonback consumes a provider's endpoint of the [Moonlight Protocol profile](https://github.com/sunfmin/moonlight-protocol/blob/main/docs/adr/0001-webdriver-profile.md), such as [tide-xcode's](https://github.com/sunfmin/tide-xcode/blob/main/docs/adr/0004-remote.md), over loopback on the development host. A remote browser reaches Moonback through authenticated Rex forwarding, as ADR 0001 leaves cross-device access to Rex. No part listens on a public interface.

The owner's session is separate from each agent's. Controls act only on the scene of their own session. They name a control by semantic ID, as the [scene boundary](https://github.com/sunfmin/moonlight-protocol/blob/main/docs/adr/0002-scene-boundary.md) decides. A provider reload refreshes the view live, restores compatible state and says when it reset.

## Frames and versions

A live frame is ephemeral and nothing stores it. Only a deliberate capture turns a frame into a version. The capture goes through the existing ingest and keeps the provider's revision, scenario, variant and observation beside the PNG. A session's target picks its provider, and only a capture on that target's own device can be approved (ADR 0007). Annotations and decisions attach to that immutable version, not to a frame.

Moonlight keeps versions, annotations and owner decisions. Recorded flows and their replay live in the [trot-cli](https://github.com/sunfmin/trot-cli) ledger. Moonlight refers to a flow there and copies none of it.
