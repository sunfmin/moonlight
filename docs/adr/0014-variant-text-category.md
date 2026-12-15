# Label a variant by its text size where it names one

Accepted 2026-12-15. Claude, for Felix: [0012](0012-variant-id.md) left showing a text size in the label to a decision of its own, should the profile gain the field.

Profile 1.5 gives a Variant a `textCategory`, the text size to render with. A provider can list one variant at several text sizes with no `id`, told apart by that field alone. Read without it, they had one label: equal rows in 现场, and captures that became versions of one subject, so a verdict on one text size stood beside the other.

A variant with a `textCategory` is labelled by its locale, appearance and size, then its `textCategory` as the provider writes it: `en light 390×844 accessibility3`. Two variants that differ only in `textCategory` never share a label or a subject. A variant without `textCategory` keeps the label it had.

A variant with both shows both, its `id` last: `es light 393×852 accessibility3 · iphone-6.3-light-es-accessibility3`. The `id` alone would be shorter where it repeats the size, but the profile has no `id`, so nothing promises that a provider's ids differ between text sizes.

## Versions already kept

As in 0012, they stay under the label they were kept with, and nothing is migrated. The next capture of a variant that names a `textCategory` starts a subject of its own, open until the owner approves it. That includes a provider that wrote only an `id` and now adds the field: its subjects start over once.
