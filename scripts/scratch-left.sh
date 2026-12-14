#!/bin/sh
# tide-cli skeleton 25, fd4ec66fa87a252a: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.
# The scratch directories the tests leave (scratch/scratch.mbt makes and
# removes each one): gate.sh lists them before the tests and checks after.
#
#   scratch-left.sh list            each of this user's entries in /tmp named
#                                   with scratch.mbt's prefix, one a line
#   scratch-left.sh check <before>  fails naming each entry not in <before>
#                                   whose maker has ended
#
# An entry's name is <prefix><name>.<pid>.<random>, the pid its maker's: one
# whose maker still runs is another run's, in progress (a gate beside this
# one), and is not counted.
set -eu
cd "$(dirname "$0")/.."
prefix=$(sed -n 's/^pub let prefix : String = "\(.*\)"$/\1/p' scratch/scratch.mbt)
[ -n "$prefix" ] || {
    echo "scratch-left: no prefix in scratch/scratch.mbt" >&2
    exit 1
}
list() {
    find /tmp/ -maxdepth 1 -user "$(id -u)" -name "$prefix*" | sort
}
# The paths read, each whose maker (the pid in its name) has ended.
ended() {
    while IFS= read -r path; do
        pid=$(basename "$path" | awk -F. 'NF >= 3 { print $(NF - 1) }')
        case "$pid" in
        '' | *[!0-9]*) echo "$path" ;;
        *) kill -0 "$pid" 2>/dev/null || echo "$path" ;;
        esac
    done
}
case "${1:-}" in
list) list ;;
check)
    left=$(list | comm -13 "$2" - | ended)
    [ -z "$left" ] || {
        echo "scratch-left: the tests left these in /tmp; make each with @scratch.with_dir, which removes it:" >&2
        printf '%s\n' "$left" >&2
        exit 1
    }
    ;;
*)
    echo "usage: scratch-left.sh list | check <before>" >&2
    exit 2
    ;;
esac
