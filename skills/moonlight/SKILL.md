---
name: moonlight
description: Use when showing the owner app screens to review, reading their notes or approvals, or opening live screens (现场).
---

# Moonlight

When the owner mentions Moonlight, use its browser page to review PNGs and captures or drive a live app. If the page won't open, 现场 is missing or the owner can't add notes (不能标注), check `moonlight service show` and `moonlight doctor`. For a selection copied with 复制上下文, follow its image and discussion commands on the same machine.

Start with `moonlight doctor` on a new host. The owner's Moonlight is at http://localhost:47127, kept there by `moonlight service install`: never start a server of your own for the owner. Read `moonlight --help` for available commands and `moonlight <command> --help` before using a command for the first time.
