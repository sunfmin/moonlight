#!/bin/sh
# The definition of "may land": the same wherever it runs
# (`tide-cli help gate`).
set -eu
cd "$(dirname "$0")"
start=$(date +%s)
# The toolchain MoonBit's default channel offers now, whatever the PATH of
# the shell that started it: scripts/moon-path finds or installs it beside
# any other, and fails unless it prints exactly the pair the channel names.
# Every step below runs on that one pair, which the gate names first.
. scripts/moon-path
echo "gate: $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC" >&2

moon fmt --check
# A warning is an error: a table's missing variant fails here.
moon check --deny-warn --target native
moon check --deny-warn --target js cmd/browser
# The protocol's fixtures, which the tests read, before them.
npm ci --no-audit --no-fund --ignore-scripts --prefer-offline
# The pure packages' contracts, alone, before the tests.
moon prove
# Every scratch directory a test makes is gone after: one the steps up to the
# browser tests leave (its maker ended) fails below, named
# (scripts/scratch-left.sh).
scratch_before=$(mktemp)
trap 'rm -f "$scratch_before"' EXIT
scripts/scratch-left.sh list >"$scratch_before"
# The tests, the real binary's among them, run by slimfit in place of
# `moon test`: it holds the change to its baseline (`slimfit help
# factorium`).
slimfit check
ruby tests/release.rb
# What a cut releases, built into a temporary directory, its formula checked
# (packaging/release.sh). First, as it renews a stale version stamp: the
# build after it then reuses cmd/main's, one release build per gate.
packaging/release.sh dry _build/packaged
# The headless Chromium playwright-core pins, under ~/Library/Caches/ms-playwright:
# downloaded once on a host that lacks it, never a browser of the system's.
node node_modules/playwright-core/cli.js install --no-progress chromium-headless-shell
node tests/live.mjs _build/packaged/moonlight
# Each browser scenario on a stage and a store state of its own
# (tests/fixture.mjs); render, owner and swap add their pictures to _build/renders.
rm -rf _build/renders
for scenario in browser navigation render owner delivery swap; do
    node "tests/$scenario.mjs" _build/packaged/moonlight
done
node tests/sources.mjs _build/packaged/moonlight
# The landing runs outside the worker guard, like the real tracker contract.
if [ -z "${FACTORIUM_WORKER:-}" ]; then
    node tests/sources.mjs _build/packaged/moonlight real
fi
if ! lightbox add --submitter "Moonlight browser tests" _build/renders >_build/handoff.json 2>_build/handoff.log; then
    echo "gate: Lightbox unavailable, renders remain in _build/renders" >&2
fi
# After the last step that runs moonlight or makes scratch: the tests,
# release.sh dry's build, the browser tests and the binary they serve.
scripts/scratch-left.sh check "$scratch_before"
moon build --target native --release
# The documents, each under its kind and within its budget.
docfit check
# Every tie truefit judges without the real system: each stand-in against its
# cases, and each promise an ADR makes tied to the test that keeps it.
truefit check
# Each model truefit.toml declares, and the traces that back it, checked
# here where no promotion stage checks them: no factorium.toml, or one whose
# `[gate] slow` names no script (`tide-cli help gate`). Both are read as it
# runs; the record it rewrites is regenerated.
if grep -q '^[[:space:]]*\[\[model\]\]' truefit.toml &&
    ! grep -q '^[[:space:]]*slow[[:space:]]*=.*\.sh' factorium.toml 2>/dev/null; then
    truefit model >/dev/null
fi
echo "gate: green in $(( $(date +%s) - start ))s" >&2
