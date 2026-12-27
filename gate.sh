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
scratch_before=_build/scratch-before
scripts/scratch-left.sh list >"$scratch_before"
# The tests, the real binary's among them, run by slimfit in place of
# `moon test`: it compares the change with its baseline.
slimfit check
ruby tests/release.rb
# Check the tagged build and formula before dry restores the development stamp.
sendoff_said=$(sendoff --version 2>&1) || sendoff_said="no sendoff: $sendoff_said"
sendoff_has=$(printf '%s\n' "$sendoff_said" | sed -nE 's/^sendoff ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')
if [ "$(printf '%s\n' 0.1.0 "$sendoff_has" | sort -t. -k1,1n -k2,2n -k3,3n | sed -n 1p)" != 0.1.0 ]; then
    echo "gate: sendoff check needs sendoff 0.1.0 or newer, got '$sendoff_said'. Run brew upgrade sunfmin/tap/sendoff (or brew install sunfmin/tap/sendoff)." >&2
    exit 1
fi
sendoff check
packaging/release.sh dry _build/packaged
# The headless Chromium playwright-core pins, under ~/Library/Caches/ms-playwright:
# downloaded once on a host that lacks it, never a browser of the system's.
node node_modules/playwright-core/cli.js install --no-progress chromium-headless-shell
node tests/live.mjs _build/packaged/moonlight
# Each browser scenario on a stage and a store state of its own
# (tests/fixture.mjs); render, owner and swap add their pictures to _build/renders.
rm -rf _build/renders
for scenario in browser navigation render owner feedback swap; do
    node "tests/$scenario.mjs" _build/packaged/moonlight
done
node tests/sources.mjs _build/packaged/moonlight
# After the last step that runs moonlight or makes scratch: the tests,
# release.sh dry's build, the browser tests and the binary they serve.
scripts/scratch-left.sh check "$scratch_before"
moon build --target native --release
# The documents, each under its kind and within its budget.
docfit check
# Tie each promise an ADR makes to the test that keeps it.
truefit check
# Check any models declared here along with their traces.
if grep -q '^[[:space:]]*\[\[model\]\]' truefit.toml; then
    truefit model >/dev/null
fi
echo "gate: green in $(( $(date +%s) - start ))s" >&2
