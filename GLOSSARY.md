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
