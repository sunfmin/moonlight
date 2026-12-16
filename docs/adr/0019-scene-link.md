# The address of 现场 names the scene it shows

Accepted 2026-12-16. An agent that wanted the owner to look at a live scene could only say which one, and with ten or more apps registered Felix found the app, the platform, the scene and the variant by hand. Felix decided: a link to one scene of 现场, and the link only. A link that Moonlight also pushes was refused, because factorium is the one way messages reach the owner.

## The address

`#page=live&app=…&target=…&scenario=…&variant=…`. The app is named by its id ([0016](0016-app-choice.md)), its project and source, so the link holds when its provider restarts at another port. The target is its key, such as `ios/iphone`, and the variant its `id` ([0012](0012-variant-id.md)), or its label where it has none. An app known only by its provider's url has no link.

The address follows what is shown. Each place the owner chooses is an entry of the history, so Back shows the one before. Where the page settles by itself, on an app's first scene or away from a link that leads nowhere, it makes none.

## Opening one

A link only shows. It never acts on the app, sends a note or gives a verdict, and it carries no token. The passkey is still asked for by a button ([0017](0017-one-service.md)), and not at all while the owner is signed in. A scene the session already shows is not started again, so a reload keeps what was typed.

While no provider serves that app on that target, the page names what it waits for and opens it once it registers; no other app or platform stands in. A scenario that is gone is said, and the app opens at its first. A variant that is gone is said, and its scenario opens at its first.

## The command

`moonlight link` prints the link from the registry alone, whether or not a server runs. A name no registered provider has is refused with the ones it has. A provider lists its scenes only to a session, so the command opens one of its own and ends it.

## Consequences

Claude, for Felix, chose that a missing variant keeps its scenario, as the nearest to what the agent meant. Undo: drop the parameters, and `#page=live` opens as before.
