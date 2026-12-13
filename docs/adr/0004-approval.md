# Approve appearance and behavior separately

Accepted 2026-12-13. Felix, control design session on approval scope and invalidation, “全部按推荐。” It applies [tide-xcode's approval decision](https://github.com/sunfmin/tide-xcode/blob/main/docs/adr/0005-approval.md) to the store.

## Two verdicts

A visual approval covers one version: screen, scenario, variant, target, PNG digest, the runtime that rendered it and source revision. Only a version observed on the target's own device is approved (ADR 0007). A flow approval covers one flow of the trot-cli ledger, replayed on its target's device (ADR 0007): source revision, scenario, variants, ordered semantic actions and the expected transitions and outcome. Each verdict records the owner identity that gave it. Today's approve toggle has no owner provenance. Its rows, old reviews and annotations stay as history.

Only an authenticated owner action records a verdict. An agent may propose a verdict or request review, and the store keeps that as a request. A verdict against a version or flow that is no longer current is refused as stale.

## Invalidation

A verdict is bound to what it covers, so a change reopens just the verdicts it touches. A new version reopens the visual approval of its screen, scenario and variant. A changed action, route, intermediate state or outcome reopens each flow approval that includes it, and so does a changed target. Unrelated changes keep existing decisions. The browser shows the reason, the scope and the next action.

The PNG digest can share bytes but cannot confer behavior approval. Say a build turns the Save button into one that discards, and the screen renders identically. Ingest reuses the matching PNG, so the visual approval stands. The flow approval of editing and saving reopens.

## Unchanged contract

Offline ingest and annotation delivery (ADR 0002) work as they do now. A live capture is one more way to make a version.
