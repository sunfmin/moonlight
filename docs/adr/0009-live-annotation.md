# The live frame only annotates; notes are sent on the app's own project

Accepted 2026-12-14. Supersedes 0006's rule for the wheel over the frame. Felix could neither annotate nor send feedback from 现场: a click on the frame tapped the app, the wheel over a list scrolled it, and only a capture form, with the project and screen typed by hand, made a version to annotate. He settled the rest one question at a time: “the frame never acts on the app”, “capture on send, prefilled”, the project “matched strictly” to what the provider answers, and points and boxes “按推荐”.

## The frame only annotates

A press on the live frame never reaches the app, and the wheel over the frame only pans the picture in the browser. Every action on the app is in the console beside it: the controls, typing, and each scroll container of the scene with ↑ ↓ that scroll it. This replaces 0006's rule that the wheel over a scroll container scrolls it in the app; an agent's `act` still scrolls the container under a point.

The first press freezes the frame. A click drops a numbered point and a drag draws a numbered box, each with its note field, and several can be made on the one frozen frame. While it is frozen the console's actions wait, so the app stays on the frame annotated.

## Sending

«发送» captures the frozen frame as a version and keeps every note on that version, in one submission: `POST /live/:id/annotate {"frame", "notes"}`. A frame the app has left since is refused, since the notes would mark pixels nobody saw. The frame then goes live again, and the console links to the notes in 反馈. The live page keeps no list of past notes. There is no other capture in the browser.

The screen is the title of the scene shown. The project is the app's, as the provider answers it from profile 1.4 (`moonlight:app`, [protocol ADR 0008](https://github.com/sunfmin/moonlight-protocol/blob/main/docs/adr/0008-app-project-and-source.md)), matched by name and never chosen by the user; a project of that name is made when none exists.

The source repository the provider answers becomes the project's source: its local root where the provider gives one and it holds that origin, else the Factorium checkout of that origin. From there 0002 finds or registers the checkout and delivers. A project that stays unbound keeps its notes and says why.

A provider older than 1.4 names no app: its session cannot be annotated, and the console says which profile the provider must serve.

A session bound to no platform is annotated too. Its capture stays history and cannot be approved (0007), and its notes are delivered like any other.

## The box

An annotation marks a point, or a box from that point: `x`, `y`, `width` and `height`, fractions of the version from its top left, `width` and `height` 0 for a point. The studio and 反馈 draw each where it lies. A delivered issue names the note's place in words and asks for `moonlight annotation --marked`, the version's picture with each of its notes drawn and numbered.
