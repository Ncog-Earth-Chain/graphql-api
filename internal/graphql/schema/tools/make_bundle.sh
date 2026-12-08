#!/bin/sh
#
# This bundles the GraphQL schema tree into a single source file so it can be compiled with the code base.
#
# POSIX sh ON PURPOSE, AND THE SHEBANG IS NOT THE ONLY CALLER. internal/graphql/schema/schema.go
# records the entry point as `//go:generate sh ./tools/make_bundle.sh`, so `go generate` runs this
# under /bin/sh whatever the shebang says -- and on Debian/Ubuntu that is dash. A first attempt at the
# ordering fix below used bash's `read -r -d ''`, which dash rejects with "read: Illegal option -d"
# while the surrounding redirection still SUCCEEDS: the result was a bundle.go containing an empty
# schema and an exit status of 0. Measured 2026-12-08: 2147 lines became 5, rc=0. So: no bashisms, and
# the output is validated before it replaces anything (see the bottom of this file).
#
# THE FILE ORDER IS SORTED, EXPLICITLY, AND THAT IS NOT TIDINESS. This used to be
#
#     find "$BASE_FOLDER/definition" -name '*.graphql' -print0 | xargs -0 -I{} sh -c "cat {}; echo ''"
#
# and `find` emits directory order, which is whatever the filesystem hands back -- not sorted, and not
# the same on two machines. bundle.go is a GENERATED FILE THAT IS COMMITTED, and CI regenerates it and
# runs `git diff --exit-code` on the result, so an unordered generator makes that check a coin toss
# decided by the filesystem of whoever ran it last. It was red in graphql-api CI from 2026-12-06 to
# 2026-12-08 for exactly this: the committed bundle was generated on NTFS, which returns sorted
# entries, and the runner's ext4 does not, so CI produced the same 1950 lines in a different order and
# reported a 1950-line diff. Nothing about the schema had changed.
#
# Sorting is safe here because GraphQL SDL is order-independent for type definitions -- the bundle is a
# set of declarations, not a sequence -- so this changes the bytes and not the schema. LC_ALL=C is part
# of it: a locale-dependent collation would reintroduce the same difference between machines.
set -eu

PACKAGE="gqlschema"
FILE="bundle.go"
BASE_FOLDER="$(dirname "$0")/.."
DEFS="$BASE_FOLDER/definition"

die() {
	echo "make_bundle.sh: $*" >&2
	echo "make_bundle.sh: $FILE was NOT changed." >&2
	exit 1
}

[ -d "$DEFS" ] || die "$DEFS does not exist, so there is no schema to bundle"

# The sorted file list, newline-delimited because `read -d` is not POSIX. A path containing a newline
# would therefore be split into two, so COUNT IT BOTH WAYS and refuse rather than emit a silently
# truncated bundle: NUL-delimited find gives the true number of files, newline-delimited gives the
# number of lines, and they differ exactly when some path contains a newline.
files=$(find "$DEFS" -name '*.graphql' -print | LC_ALL=C sort)
n_lines=$(printf '%s\n' "$files" | grep -c . || true)
n_files=$(find "$DEFS" -name '*.graphql' -print0 | tr -dc '\000' | wc -c | tr -d ' ')
[ "$n_files" -gt 0 ] || die "found no *.graphql under $DEFS"
[ "$n_lines" = "$n_files" ] || die "a schema path contains a newline ($n_files files, $n_lines lines); refusing to guess"

tmp=$(mktemp) || die "mktemp failed"
trap 'rm -f "$tmp"' EXIT

{
	echo "package $PACKAGE"
	echo ""
	echo "// Auto generated GraphQL schema bundle"
	echo "const schema = \`"
	printf '%s\n' "$files" | while IFS= read -r f; do
		[ -n "$f" ] || continue
		cat "$f"
		echo ''
	done
	echo "\`"
} >"$tmp"

# NEVER REPLACE A GOOD BUNDLE WITH A BROKEN ONE. The dash failure above produced a syntactically valid
# Go file holding an empty schema, and `go build` compiles that happily -- the breakage only shows up
# as graphql.MustParseSchema panicking when the server starts. These checks are what turns that into a
# non-zero exit here, where someone is looking.
grep -q '^type Query {' "$tmp" || die "the generated bundle has no root Query type: the concatenation failed"
grep -q '^schema {' "$tmp" || die "the generated bundle has no root schema block: the concatenation failed"
gen_lines=$(wc -l < "$tmp" | tr -d ' ')
[ "$gen_lines" -ge 500 ] || die "the generated bundle is only $gen_lines lines (expected >= 500): the concatenation failed"

cat "$tmp" >"$BASE_FOLDER/$FILE"
echo "make_bundle.sh: $FILE written from $n_files schema files, $gen_lines lines"
