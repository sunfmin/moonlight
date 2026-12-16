# Keep one service at http://localhost:47127, and swap it at each upgrade

Accepted 2026-12-16. Amends [0006](0006-live-control.md) where a session's end on restart changes. Amended by [0018](0018-live-workbench.md): a kept note stays on its own frame. Felix: live review must have one address that always works. A server was started by hand in a terminal tab on any port, so its address died with the tab, and an upgrade left the old version running.

## The address

`moonlight service install` has launchd run `moonlight serve` on the default store, at login and again whenever it ends. Its address is `http://localhost:47127`, and it never moves to another port: while another process holds that one, `service show` and `doctor` name it. The agent is loaded into the user's desktop session, the one launchd fills from the installed agents at each login.

The passkey is of `localhost`, so a page asked for on `127.0.0.1` is redirected to the same one there. An agent's calls on `127.0.0.1` are answered, never redirected.

`serve` by hand stays, for tests and other stores. The service finds providers as [0013](0013-provider-discovery.md) says, and starts none.

## The swap

The service looks each second whether the program it was started by is another version, and then ends at once, for launchd to start that one. An open live session holds nothing up. Felix: 「不管开不开，直接换」. A program that is missing or does not run is no version, so an upgrade half done or broken leaves the old one serving.

The owner's sign-in ends with the process, as 0006 says. Kept on disk it could be read by an agent, which runs as the same user. So a swap costs one touch of the passkey.

The page is not reloaded. It keeps the last frame and the notes not yet sent, which can still be written. Its button signs in once and opens a session on the same app, at the scenario and variant shown before; where the app has them no more, it starts over and says why. While that app does not run the button waits, even where another one does. 0006 had the page drop all of it.

The scene starts again, so a kept note lies on a new frame: the page says to check its place before sending. The page asks by a button, never by a passkey prompt of its own: a prompt nobody asked for teaches the owner to approve what an agent could also raise.

## Consequences

An open page runs the old version's code until the owner reloads it, so a release keeps answering the page before it.

Undo: `moonlight service remove`, and `moonlight serve` by hand works as before.
