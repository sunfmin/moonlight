# 现场 is a workbench: notes lie across frames, and a mode presses the app

Accepted 2026-12-16. Supersedes [0009](0009-live-annotation.md) in two points: the frame can act on the app, and one sending covers several frames. Amends [0017](0017-one-service.md) where a kept note lies on a new frame. Felix compared three working layouts over eleven apps' real pictures and chose the workbench: 「选 A」.

## Looking

Three columns fill the window: the apps and their scenes, the picture fitted whole, the notes. Choosing an app, a scene, a platform or an appearance is one click and no new sign-in. The platform and the appearance chosen stay, for a scene that has them.

The search covers the scenes of every app. A provider names its scenes only to a session, so `GET /live/scenes` opens one of its own on each app, the first time the owner searches, and ends it. It answers the owner alone.

## Two modes

标注 is the default, and in it nothing reaches the app: no press, drag or wheel. 操作 App is a mode the owner turns on: a press on the frame acts on the control there, the wheel scrolls the container under the pointer, and no note is made. 0009's words were “the frame never acts on the app”. The default keeps what they were for, that a press made to note never changes the app. The console's lists of controls are gone.

A press that hits nothing, or after which neither a control nor the picture changed, says so.

## Notes across frames

The first note on the app's frame marks it, and the server holds it from then: `POST /live/:id/hold {"frame"}` answers the id it is `held` by. The app moves on freely, to another scene, platform or app. Each note is sent with the very frame it was made on: `POST /held/:id/annotate` and `/held/:id/context`, as 0009 and 0010 say for one frame. A frame the app had left before it was held is refused, and its notes say so.

«发反馈» files each marked frame's notes under its own app's project. One that cannot be sent stays, with why, and the rest are sent. «复制上下文» joins the contexts in the order the frames were marked, each saying which of the page's numbers it holds.

A held frame is a file beside the store, `held/<id>.json`. The server is swapped at each upgrade (0017), and in its memory the frames would go with it. It is no version: only sending or copying makes one (0003). It goes when its last note does. At most 64 are held, the oldest let go first, for browsers closed on their notes.

So after a swap a note still lies on its own picture, and 0017's warning to check its place is gone.

## Consequences

Notes not yet sent live in the page alone. A reload loses them, as before.

Undo: for the mode, remove it and bring the console's list back. For the rest, the page as 0009 had it.
