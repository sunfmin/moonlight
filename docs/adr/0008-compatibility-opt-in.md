# Let a target accept an iOS app on a Mac where its owner opts in

Accepted 2026-12-13. Amends [0007](0007-platform-provenance.md). Felix, control session: tide-xcode is a demo project and is not tested on physical devices; “Mac 上的 iOS host 算数”: in tide-xcode, the iOS host's app on the Mac counts as iPhone and iPad evidence.

The rule is the [protocol's compatibility opt-in](https://github.com/sunfmin/moonlight-protocol/blob/main/docs/adr/0007-compatibility-opt-in.md), profile 1.3.

## Targets

A target may list the environments it accepts, `accept`. Absent, it accepts device alone, as in 0007. A target that lists compatibility is satisfied by a runtime of its platform in another family's compatibility mode. A simulator or a virtual machine never satisfies a target, listed or not.

The opt-in travels with the target, unchanged, wherever a target goes: a live session's `moonlight:target`, asked on profile 1.3; the observation a capture keeps; a flow's binding in the trot-cli ledger. Eligibility is judged against the target the capture's session asked for. A version's key stays its platform and device family, so its subject does not change.

## Showing it

Each version names its runtime's environment beside it, with its limitations. Compatibility evidence is never shown as device.

`/live/targets` lists targets device only; `?accept=compatibility` lists a target no device serves as available where a compatibility runtime serves it, with that runtime, and its row's `target` carries the opt-in that opens the session. The 现场 page asks with the opt-in, no longer offering device-only targets alone, by the same decision of 2026-12-13: such a target is offered with its host named 兼容模式（不是真机）.

## Consequences

Claude, for Felix, put the opt-in in the target over a project setting in Moonlight's store, which would be a second home: the profile compares a capture's target with the one asked, accept included. An agent may ask with the opt-in too; only the owner's passkey gives a verdict, and the environment is in view. Undo: drop `accept` from the targets Moonlight passes on, and these rules return to 0007's.
