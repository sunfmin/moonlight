# Let an agent withdraw a request and retire a subject

Accepted 2026-12-17. Claude, for Felix, after an agent rendering TodoTide found its 36 old screens still asked of the owner on 2026-12-17. A changed variant label, as in [0015](0015-variant-text-category.md), starts new subjects, and the old ones stayed on the wall asking the owner, with no way for an agent to take them back.

An agent withdraws one request with `moonlight request --withdraw <id> --reason`. It retires a subject the app no longer draws with `moonlight retire --version <id>… --reason`. Each is a row of its own beside the requests (`withdrawals`, `retirements`), with why. Nothing is deleted, and a verdict is never written or hidden.

A retirement covers the versions of its subject made before it. While no version of the subject but a live capture comes after it, those versions are history: none is `current`, and → passes them by. Their standing is superseded, `已退役：` and the reason. A request made before it answers the same in `verdicts`, and `request` refuses the subject. A version the owner approved still answers approved, and `verdicts` judges every verdict as before.

Any version of the subject made after the retirement brings it back, open. That includes one of the same pixels, which ingest would otherwise reuse. The requests made before the retirement stay superseded. An agent that wants the owner to look again asks again.
