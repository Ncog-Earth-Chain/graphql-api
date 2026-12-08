#!/bin/bash
#
# This bundles the GraphQL schema tree into a single source file so it can be complied with the code base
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
# of it: a locale-dependent collation would reintroduce the same class of difference between machines.
#
# The read loop replaces `xargs -0 -I{}`, which interpolated the path into a `sh -c` string unquoted
# and would have split on a path containing a space.
PACKAGE="gqlschema"
FILE="bundle.go"
BASE_FOLDER="$(dirname "$0")/.."

# Make the bundle file content by combining the *.graphql files
{
  echo "package $PACKAGE"
  echo ""
  echo "// Auto generated GraphQL schema bundle"
  echo "const schema = \`"
  find "$BASE_FOLDER/definition" -name '*.graphql' -print0 |
    LC_ALL=C sort -z |
    while IFS= read -r -d '' f; do
      cat "$f"
      echo ''
    done
  echo "\`"
} >"$BASE_FOLDER/$FILE"
