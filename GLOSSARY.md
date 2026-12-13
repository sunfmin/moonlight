# Moonlight vocabulary

- A **project** names a collection of screens on this machine.
- A **screen** is a named view inside a project. Its name stays the same as the pixels change.
- A **version** is one revision of a screen with a permanent ID and a reference to the original PNG by its SHA-256 digest.
- A **submission** groups the new versions from one ingest in the journal.
- A **review** records favourite and approval choices and annotations for one version.
- An **annotation** is a numbered note pinned to a point on that version, measured in fractions from the top left. Handling it adds a response.
- A **source** is the local Git repository that produced a project’s images. Its name can differ from the display name.
- A **binding** assigns a project's new annotations to a local Factorium checkout.
- A **receipt** links one delivered annotation to the review issue it created or joined.
- A **live session** is one browser's connection to a provider's scene. The owner's session and each agent's are separate.
- A **frame** is what a live session shows now. It is ephemeral until a **capture** turns it into a version.
- A **flow** is an ordered list of semantic actions with expected transitions and outcome, kept in the trot-cli ledger.
- A **verdict** is an owner's decision with the owner's identity. A **visual approval** covers one version's appearance. A **flow approval** covers one flow's behavior. An agent's proposal is a request, never a verdict.
- A verdict is **stale** once the version or flow it covers is no longer current.
- The **owner key** is the one passkey the owner enrolled. A verdict is its signature over a **statement** of what the verdict covers.
- A live session's **token** opens that session alone. The owner's session also needs the owner's **sign-in**, a passkey signature over a one-time nonce.
- A **recording** is a live session's actions as the profile's ActionRecords, handed to trot-cli. Moonlight keeps none.
