# Sign each verdict with the owner's passkey

Accepted 2026-12-13. Felix asked for “explicit owner authentication”, “verifiable owner decisions” for tide-xcode, and “UI approval requires the real owner. No auto-approval.” Agents run on the same host as the same user. They can read any token, cookie or key file Moonlight could keep, and they can write the store.

## Decision

The owner enrolls one WebAuthn passkey from the browser, on `http://localhost`. Its relying party is `localhost`, and its private key stays on the owner's device. Each verdict is an assertion over a statement that the server proposes. The statement holds the decision, the subject, what the subject is now, its source revision, and the SHA-256 of the previous statement about that subject. The assertion's challenge is the statement's SHA-256, and the user must be present and verified.

The store keeps the statement and the assertion. A verdict counts only when the enrolled key's signature verifies and its chain of previous statements holds. Moonlight checks signatures with the system `/usr/bin/openssl`. Anyone can repeat the check from what `moonlight verdicts` answers. A forged, edited or replayed row verifies as nothing. A statement about a subject that changed since it was proposed is refused as stale.

## One press for a group

Amended 2026-12-17: a TodoTide review took 45 presses, and Felix chose to decide each subject alone, then sign all with one (「开」).

The ✓ keeps a decision pending: its statement, never a verdict. 待签名 lists every pending decision with its picture, an agent's in plain view, and the press signs exactly those the page sent, by SHA-256. It signs `{"moonlight": "verdict-group/1", "members": [...]}`, each member's statement by hex SHA-256; the challenge is the group's SHA-256. Each member is kept as a verdict with the group beside it, and counts only when the group lists it, the signature verifies and its chain holds. A member stale at the press is named and left out.

A member edited, added or replayed verifies as nothing. The others stand, as each row keeps its own copy of the group. Verdicts signed alone stay valid.

## Limits

The first enrollment is trusted on first use, and no later enrollment can replace it. An agent could enroll before the owner does, or rewrite the key and every row together. So a consumer such as tide-xcode trusts the owner key whose fingerprint it pinned, never whatever key the store holds. An agent can still delete verdicts, but it cannot forge one.

Considered: a server-held token or HMAC key, which any same-user agent can read; and Rex forwarding as proof of the owner, which Moonback cannot tell from local traffic.
