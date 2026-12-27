#!/bin/sh
# sendoff and the tap call build for the arm64 macOS binary and formula.
# The gate uses dry for its browser tests. Moonlight's release workflow
# calls binary and publish for the Linux and Windows archives.
set -eu
cd "$(dirname "$0")/.."

NAME=$(sed -n 's/^name = "\(.*\)"$/\1/p' moon.mod)
NAME=${NAME##*/}
# The formula's class: the name in CamelCase, as Homebrew names it.
CLASS=$(printf '%s\n' "$NAME" | awk -F- '{ for (i = 1; i <= NF; i++) printf "%s%s", toupper(substr($i, 1, 1)), substr($i, 2) }')
REPO=https://github.com/sunfmin/$NAME
ARCHS=arm64
MACOS_MIN=14.0
# The binary's version, written by cmd/main's pre-build. moon runs it again
# only when the stamp is missing (its input is moon.mod), so build removes a
# stamp that is not the one this build wants, and a release's build removes
# its own after: a development build on an unchanged tree reuses the last
# one.
STAMP=cmd/main/version.mbt

usage() {
    echo "usage: release.sh build <vX.Y.Z[-pre]> <outdir> | binary <vX.Y.Z[-pre]> <outdir> | publish <vX.Y.Z> <dir> | desc | agent | dry [<outdir>]" >&2
    exit 2
}

# check_desc: answers (in $desc) moon.mod's description, or refuses it,
# naming the rule it breaks.
check_desc() {
    desc=$(sed -n 's/^description = "\(.*\)"$/\1/p' moon.mod)
    refuse=
    lower=$(printf '%s' "$desc" | tr '[:upper:]' '[:lower:]')
    if [ -z "$desc" ]; then
        refuse="it is empty: moon.mod needs a description"
    elif [ ${#desc} -gt 80 ]; then
        refuse="it is ${#desc} characters, over Homebrew's 80"
    else
        case $lower in
        "$NAME"*) refuse="it starts with the tool's name" ;;
        *binary* | *"parses a command"*) refuse="it says how the tool is built (binary, parses a command), not what it does" ;;
        *.) refuse="it ends with a period" ;;
        esac
    fi
    [ -z "$refuse" ] || {
        echo "release: refusing desc '$desc': $refuse" >&2
        exit 1
    }
}

# for_agents: answers (in $agent) the formula's lines marking the tool an
# agent's, empty when it has no skill: `# audience: agent`, and `#
# agent-when:` the skill's description on one line, its one home being
# skills/<name>/SKILL.md's front matter. Refuses a skill whose description
# does not begin with `Use when` or exceeds 150 characters.
for_agents() {
    agent=
    skill=skills/$NAME/SKILL.md
    [ -f "$skill" ] || return 0
    # The front matter's description, its folded lines joined: a value on
    # its line, or under `>`/`|` and their variants, or quoted.
    when=$(awk '
        NR == 1 { if ($0 != "---") exit; next }
        $0 == "---" { exit }
        on && /^[^ \t]/ { exit }
        /^description:/ { on = 1; sub(/^description:[ \t]*/, ""); if ($0 ~ /^[>|][-+]?$/) next }
        on { sub(/^[ \t]+/, ""); sub(/[ \t]+$/, ""); if ($0 != "") { printf "%s%s", sep, $0; sep = " " } }
    ' "$skill" | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/")
    case $when in
    "Use when"*) ;;
    *)
        echo "release: $skill's description \"$when\" does not begin with 'Use when': say there when an agent should reach for $NAME, which the formula carries as its agent-when (tide-cli help release)" >&2
        exit 1
        ;;
    esac
    # Count UTF-8 characters even under a byte-oriented locale.
    characters=$(printf '%s' "$when" | LC_ALL=C tr -d '\200-\277' | wc -c)
    if [ "$characters" -gt 150 ]; then
        echo "release: $skill's description exceeds 150 characters" >&2
        exit 1
    fi
    agent="  # audience: agent
  # agent-when: $when
"
}

# scratch: makes a new directory in $TMPDIR, and prints it. A bare `mktemp`
# on macOS makes it in the user's own whatever $TMPDIR says, where a killed
# run's stays.
scratch() {
    base=${TMPDIR:-/tmp}
    mktemp -d "${base%/}/$NAME-release.$$.XXXXXXXX"
}

# bundle <warren>: `warren build --bundle` of cmd/main into dist/. warren
# builds in /tmp/warren-bundle.<its pid>.<random> (moonbitlang/async's
# tmpdir, which reads no TMPDIR on macOS or Linux) and removes it when it
# ends, on a TERM too, but not when it is killed: `release.sh dry` sent KILL
# during this step left 37 MiB (`du -sh`, 2026-12-15). So each of this
# user's whose maker has ended is removed here, before and after; one whose
# maker still runs (a build beside this one) is kept.
bundle() {
    bundle_sweep
    status=0
    "$1" build --bundle --server-entry cmd/main || status=$?
    bundle_sweep
    return "$status"
}

bundle_sweep() {
    find /tmp/ -maxdepth 1 -user "$(id -u)" -name 'warren-bundle.*' | while IFS= read -r dir; do
        pid=$(basename "$dir" | awk -F. 'NF >= 3 { print $(NF - 1) }')
        case "$pid" in '' | *[!0-9]*) continue ;; esac
        kill -0 "$pid" 2>/dev/null || rm -rf "$dir"
    done
}

# binary <release or empty> <outdir>: the binary in <outdir>, `<name>`, or
# `<name>.exe` on Windows; answers (in $version) the version it says, and (in
# $bin) its path. An empty release builds the development form.
binary() {
    if [ -n "$1" ]; then export RELEASE_VERSION="$1"; else unset RELEASE_VERSION; fi
    mkdir -p "$2"
    sh scripts/version.sh moon.mod "$2/version.mbt"
    cmp -s "$2/version.mbt" "$STAMP" || rm -f "$STAMP"
    # Stamp before Warren temporarily writes the embedded assets.
    RELEASE_VERSION=$(sed -n 's/^let version : String = "\(.*\)"$/\1/p' "$2/version.mbt")
    export RELEASE_VERSION
    rm -f "$2/version.mbt"
    warren_version=0.5.0
    tools="$PWD/_build/tools/$warren_version"
    if [ ! -x "$tools/warren" ] && [ ! -x "$tools/warren.exe" ]; then
        moon install "moonbit-community/warren@$warren_version" --bin "$tools"
    fi
    bundle "$tools/warren" || {
        rm -f "$STAMP"
        exit 1
    }
    [ -z "$1" ] || rm -f "$STAMP"
    exe=dist/main.exe
    bin=$2/$NAME
    case $(uname -s) in MINGW* | MSYS*) bin=$bin.exe ;; esac
    cp "$exe" "$bin"
    version=$("$bin" --version | tr -d '\r' | sed "s/^$NAME //")
    [ -z "$1" ] || [ "$version" = "$1" ] || {
        echo "release: $bin --version says '$NAME $version', not '$NAME $1'" >&2
        exit 1
    }
}

# Warren's --bundle passes a fresh --target-dir under warren-bundle.* to
# moon for the native build. Only the browser build uses the gate's _build.
mac_binary() {
    export MACOSX_DEPLOYMENT_TARGET=$MACOS_MIN
    binary "$1" "$2"
    archs=$(lipo -archs "$bin")
    [ "$archs" = "$ARCHS" ] || {
        echo "release: $bin holds '$archs', not '$ARCHS'" >&2
        exit 1
    }
    info=$(vtool -show-build "$bin")
    minos=$(printf '%s\n' "$info" | awk '$1 == "minos" { print $2 }')
    [ "$minos" = "$MACOS_MIN" ] || {
        echo "release: $bin has minos '$minos', expected $MACOS_MIN" >&2
        exit 1
    }
    # A stale runtime can import the macOS 26 symbol even at the right minos.
    imports=$(nm -u "$bin")
    if printf '%s\n' "$imports" | grep -qx '_posix_spawn_file_actions_addchdir'; then
        echo "release: $bin imports _posix_spawn_file_actions_addchdir, which requires macOS 26" >&2
        exit 1
    fi
}

# build <release or empty> <outdir>: the macOS arm64 binary and the formula
# in <outdir>; answers (in $version) the version the binary says. An empty
# release builds the development form.
build() {
    mac_binary "$1" "$2"
    cat >"$2/$NAME.rb" <<FORMULA
class $CLASS < Formula
${agent}  desc "$desc"
  homepage "$REPO"
  url "@URL@"
  sha256 "@SHA256@"
  version "$version"

  depends_on arch: :arm64
  depends_on macos: :sonoma

  def install
    bin.install "$NAME"
  end

  test do
    assert_equal "$NAME #{version}", shell_output("#{bin}/$NAME --version").strip
  end
end
FORMULA
    ruby -c "$2/$NAME.rb" >/dev/null
}

# Publish only a complete download for this tag. Use the same list for
# validation, checksums and both routes to a release.
publish() {
    (
        cd "$2"
        publish_tag=$1
        base=$NAME-${publish_tag#v}
        set -- "$base-linux-arm64.tar.gz" "$base-linux-x86_64.tar.gz" "$base-windows-x86_64.zip"
        for archive do
            [ -f "$archive" ] && [ ! -L "$archive" ] || {
                echo "release: missing or invalid archive $archive" >&2
                exit 1
            }
        done
        for file in * .[!.]* ..?*; do
            case "$file" in "$1"|"$2"|"$3") continue ;; esac
            if [ -e "$file" ] || [ -L "$file" ]; then
                echo "release: unexpected file $file" >&2
                exit 1
            fi
        done
        sha256sum -- "$@" >SHA256SUMS
        cat SHA256SUMS
        set -- "$@" SHA256SUMS
        if gh release view "$publish_tag" >/dev/null 2>&1; then
            gh release upload "$publish_tag" --clobber -- "$@"
        else
            gh release create "$publish_tag" --verify-tag --title "$NAME ${publish_tag#v}" \
                --notes "$NAME ${publish_tag#v} for Linux (x86_64, arm64) and Windows (x86_64). On macOS $MACOS_MIN or later (arm64), run \`brew install sunfmin/tap/$NAME\` for the signed, notarized build." \
                -- "$@"
        fi
    )
    # An upload leaves a draft a draft: published here, on its tag.
    gh release edit "$1" --verify-tag --draft=false >/dev/null
}

# Check the formula's description and agent lines before building.
case "${1:-}" in build | dry | desc) check_desc ;; esac
case "${1:-}" in build | dry | agent) for_agents ;; esac

case "${1:-}" in
build | binary)
    [ $# -eq 3 ] || usage
    # Pull requests build a -check version. Only a release tag can publish.
    printf '%s\n' "$2" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' || usage
    . scripts/moon-path
    case "$1:$(uname -s)" in
    binary:Darwin) mac_binary "${2#v}" "$3" ;;
    *) "$1" "${2#v}" "$3" ;;
    esac
    echo "release: built $bin, $NAME $version, on $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC"
    ;;
publish)
    [ $# -eq 3 ] || usage
    printf '%s\n' "$2" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || usage
    publish "$2" "$3"
    echo "release: published $NAME $2"
    ;;
desc)
    [ $# -eq 1 ] || usage
    echo "$desc"
    ;;
agent)
    [ $# -eq 1 ] || usage
    printf '%s' "$agent"
    ;;
dry)
    [ $# -le 2 ] || usage
    . scripts/moon-path
    tmp=$(scratch)
    trap 'rm -rf "$tmp"' EXIT
    out=${2:-$tmp/dist}
    build "" "$out"
    # +0.dirty: a repository with no commit yet, as `tide-cli new` leaves it.
    printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\+([0-9]+\.g[0-9a-f]+(\.dirty)?|0\.dirty)$' || {
        echo "release: $out/$NAME --version says '$version', not X.Y.Z+<commits>.g<commit>[.dirty] or X.Y.Z+0.dirty" >&2
        exit 1
    }
    echo "release: dry ok ($NAME $version, $ARCHS, $out; $TIDE_CLI_MOON, moonc $TIDE_CLI_MOONC)"
    ;;
*) usage ;;
esac
