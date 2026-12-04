#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# Self-test for scripts/check-escape-hatches.sh, per ptb#59 acceptance criteria:
#   arm 1  a fixture with banned tokens ONLY inside comments must exit 0
#   arm 2  a fixture using a banned token in code must exit 1 with the pinned message
#   control  raw matching finds the quoted token in the same fixture. An optional
#            pre-fix script argument replays the historical control, including
#            its exact diagnostic and exit status.
#
# Exit codes: 0 all arms behaved as required, 1 otherwise, 2 could not run.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$SCRIPT_DIR/check-escape-hatches.sh"

TMP="$(mktemp -d)" || exit 2
trap 'rm -rf "$TMP"' EXIT

# --- fixtures ---------------------------------------------------------------
# Arm 1: every banned token appears only inside a comment (line, doc, block,
# including a nested block). A string literal is code, not a comment, so the
# fixture deliberately keeps banned tokens out of strings.
mkdir -p "$TMP/comment-only"
cat > "$TMP/comment-only/FixtureA.idr" <<'IDR'
module FixtureA

{- leading comment -}%default{- separator -}total

-- the compiler diagnostic quotes "believe_me" verbatim here
||| docs may cite assert_total, assert_smaller, %partial, unsafePerformIO,
||| idris_crash and hole syntax ?myHole
{- a block comment quoting partial and covering,
   {- nested block quoting assert_smaller -} still a comment -}
-- a quote char literal does not open a string: '"' then -- assert_total
q : Char
q = '"'
{- A quoted "-}" and a line comment -- -}
   still contain only documentation: assert_total
-}
foo : Nat
foo = 42
IDR

# Comments inside interpolation are code comments. Delimiters inside raw
# and multiline text are literals and must leave the next declaration visible.
cat > "$TMP/comment-only/Literals.idr" <<'IDR'
module Literals

%default total

raw : String
raw = ##"A quote " and a literal {- marker"##

multi : String
multi = """
        A literal {- marker
        """

inter : String
inter = "value \{show (the Nat {- assert_total is only documentation -} 4)}"

after : Nat
after = 7
IDR
awk -f "$SCRIPT_DIR/idris2-strip-comments.awk" "$TMP/comment-only/Literals.idr" > "$TMP/literals.out" || exit 2
if ! grep -qxF 'after = 7' "$TMP/literals.out" ||
   ! grep -qF 'A quote " and a literal {- marker' "$TMP/literals.out" ||
   ! grep -qF 'A literal {- marker' "$TMP/literals.out" ||
   grep -qF 'assert_total' "$TMP/literals.out"; then
  echo "FAIL: literal or interpolated comment changed the following code" >&2
  exit 1
fi

# Arm 2: real uses in code position (never compiled — this is a lint fixture).
mkdir -p "$TMP/real-use"
cat > "$TMP/real-use/FixtureB.idr" <<'IDR'
module FixtureB

%default total

foo : Nat
foo = believe_me 42

bar : Nat
bar = ?myHole

{--- A quoted "{-" and a nested {--- note -} are documentation. -}
baz : Nat
baz = assert_total 3
IDR

fail=0

# --- arm 1: comment-only fixture must pass ----------------------------------
if bash "$CHECK" "$TMP/comment-only" > "$TMP/arm1.out" 2>&1; then
  echo "arm 1 OK: comment-only fixture exits 0"
else
  echo "arm 1 FAIL: comment-only fixture exited non-zero:"
  cat "$TMP/arm1.out"
  fail=1
fi

# --- arm 2: real use must fail with the pinned message ----------------------
rc=0
bash "$CHECK" "$TMP/real-use" > "$TMP/arm2.out" 2>&1 || rc=$?
if [[ "$rc" == 1 ]] && grep -qF "FAIL: proof escape hatch found" "$TMP/arm2.out" &&
   grep -qF 'FixtureB.idr:6:foo = believe_me 42' "$TMP/arm2.out" &&
   grep -qF 'FixtureB.idr:9:bar = ?myHole' "$TMP/arm2.out" &&
   grep -qF 'FixtureB.idr:13:baz = assert_total 3' "$TMP/arm2.out"; then
  echo "arm 2 OK: all code findings reported, exit 1"
else
  echo "arm 2 FAIL: unexpected exit $rc or missing diagnostic"
  cat "$TMP/arm2.out"
  fail=1
fi

# A directory without source cannot establish anything about proof hygiene.
mkdir "$TMP/empty" || exit 2
rc=0
bash "$CHECK" "$TMP/empty" > "$TMP/empty.out" 2>&1 || rc=$?
if [[ "$rc" != 2 ]] || ! grep -qF 'NO SCAN WAS PERFORMED' "$TMP/empty.out"; then
  echo "empty scope FAIL: expected a no-scan diagnostic and exit 2, got $rc"
  fail=1
fi

# The everyday control works from a shallow checkout or a source archive.
if ! grep -qF 'believe_me' "$TMP/comment-only/FixtureA.idr"; then
  echo "control FAIL: raw matching missed the quoted token"
  fail=1
fi

# To replay the actual pre-fix gate, pass a copy of the historical script.
# Never substitute origin/main: after merge that is a different scanner.
if [[ $# == 1 ]]; then
  OLD=$(realpath -- "$1") && [[ -r "$OLD" ]] || exit 2
  CTRL="$TMP/ctrl"
  mkdir -p "$CTRL"/{src,tests,benchmarks,integrations,templates,corpus} || exit 2
  cp "$TMP/comment-only/FixtureA.idr" "$CTRL/src/" || exit 2
  rc=0
  (cd "$CTRL" && bash "$OLD") > "$TMP/old.out" 2>&1 || rc=$?
  if [[ "$rc" == 1 ]] && grep -qF 'src/FixtureA.idr:5:' "$TMP/old.out" &&
     grep -qF 'FAIL: proof escape hatch found' "$TMP/old.out"; then
    echo "historical control OK: the original scanner rejected the quoted token"
  else
    echo "historical control FAIL: wrong reason or exit ($rc)"
    cat "$TMP/old.out"
    fail=1
  fi
elif [[ $# != 0 ]]; then
  echo "usage: $0 [pre-fix-check-script]" >&2
  exit 2
fi

if [[ "$fail" -ne 0 ]]; then
  echo "SELF-TEST FAIL"
  exit 1
fi
echo "SELF-TEST OK: comment-aware lint behaves per ptb#59"
