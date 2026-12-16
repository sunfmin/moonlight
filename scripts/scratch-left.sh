#!/bin/sh
# The scratch directories the tests leave (scratch/scratch.mbt makes and
# removes each one): gate.sh lists them before the tests and checks after.
#
#   scratch-left.sh list            each of this user's entries in $TMPDIR
#                                   named as scratch.mbt names one, one a
#                                   line
#   scratch-left.sh check <before>  fails naming each entry not in <before>
#                                   whose maker has ended
#
# An entry's name is <prefix><name>.<pid>.<random>, the pid its maker's: one
# whose maker still runs is another run's, in progress (a gate beside this
# one), and is not counted. A name that states no maker is not listed:
# $TMPDIR holds other things that start with a tool's name, and whether one
# is still in use nothing says.
set -eu
cd "$(dirname "$0")/.."
# Where scratch.mbt makes them (`base`).
tmp=${TMPDIR:-/tmp}
tmp=${tmp%/}
prefix=$(sed -n 's/^pub let prefix : String = "\(.*\)"$/\1/p' scratch/scratch.mbt)
[ -n "$prefix" ] || {
    echo "scratch-left: no prefix in scratch/scratch.mbt" >&2
    exit 1
}
# What stands where the path's name states its maker's pid.
maker() {
    set -- "${1%.*}"
    echo "${1##*.}"
}
# A glob, not find: find fails, naming it, on an entry another run removes
# while it reads the directory (24 of 300 runs beside a loop making and
# removing one entry, on 2026-12-15; this list, 0 of 300); a glob only names
# what it read, and -O asks each now.
list() {
    for path in "$tmp/$prefix"*.*.*; do
        pid=$(maker "$path")
        if [ -n "${pid##*[!0-9]*}" ] && [ -O "$path" ]; then echo "$path"; fi
    done | sort
}
# The paths read, each whose maker (the pid in its name) has ended and
# that is still there: asked after the maker, as a maker ending between
# the list and this (another gate's test) has removed its own by then.
ended() {
    while IFS= read -r path; do
        kill -0 "$(maker "$path")" 2>/dev/null || [ ! -e "$path" ] || echo "$path"
    done
}
case "${1:-}" in
list) list ;;
check)
    left=$(list | comm -13 "$2" - | ended)
    [ -z "$left" ] || {
        echo "scratch-left: the tests left these in $tmp; make each with @scratch.with_dir, which removes it:" >&2
        printf '%s\n' "$left" >&2
        exit 1
    }
    ;;
*)
    echo "usage: scratch-left.sh list | check <before>" >&2
    exit 2
    ;;
esac
