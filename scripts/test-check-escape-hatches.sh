#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# Self-test for scripts/check-escape-hatches.sh, per ptb#59 acceptance criteria:
#   arm 1  a fixture with banned tokens ONLY inside comments must exit 0
#   arm 2  a fixture using a banned token in code must exit 1 with the pinned message
#   control  the pre-fix (comment-blind) script fails arm 1's fixture — proving
#            the fixture is not vacuous. Skipped (with a note) once main carries
#            the comment-aware version, because then old == new.
#
# Exit codes: 0 all arms behaved as required, 1 otherwise, 2 could not run.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$SCRIPT_DIR/check-escape-hatches.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# --- fixtures ---------------------------------------------------------------
# Arm 1: every banned token appears only inside a comment (line, doc, block,
# including a nested block). A string literal is code, not a comment, so the
# fixture deliberately keeps banned tokens out of strings.
mkdir -p "$TMP/comment-only"
cat > "$TMP/comment-only/FixtureA.idr" <<'IDR'
module FixtureA

%default total

-- the compiler diagnostic quotes "believe_me" verbatim here
||| docs may cite assert_total, assert_smaller, %partial, unsafePerformIO,
||| idris_crash and hole syntax ?myHole
{- a block comment quoting partial and covering,
   {- nested block quoting assert_smaller -} still a comment -}
-- a quote char literal does not open a string: '"' then -- assert_total
q : Char
q = '"'
foo : Nat
foo = 42
IDR

# Arm 2: real uses in code position (never compiled — this is a lint fixture).
mkdir -p "$TMP/real-use"
cat > "$TMP/real-use/FixtureB.idr" <<'IDR'
module FixtureB

%default total

foo : Nat
foo = believe_me 42

bar : Nat
bar = ?myHole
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
if bash "$CHECK" "$TMP/real-use" > "$TMP/arm2.out" 2>&1; then
  echo "arm 2 FAIL: real-use fixture exited 0 (banned token not caught)"
  fail=1
elif grep -q "FAIL: proof escape hatch found" "$TMP/arm2.out" &&
     grep -q "FixtureB.idr" "$TMP/arm2.out"; then
  echo "arm 2 OK: real-use fixture exits 1 with the pinned FAIL message"
else
  echo "arm 2 FAIL: exited non-zero but output is not the pinned failure:"
  cat "$TMP/arm2.out"
  fail=1
fi

# --- control: the pre-fix comment-blind script must FAIL arm 1's fixture ----
OLD=""
if git rev-parse --verify -q origin/main > /dev/null 2>&1; then
  git show origin/main:scripts/check-escape-hatches.sh > "$TMP/old-check.sh" 2> /dev/null && OLD="$TMP/old-check.sh"
fi
if [ -n "$OLD" ] && ! cmp -s "$OLD" "$CHECK"; then
  # The pre-fix script takes no scope arguments and scans its hardcoded SCOPE
  # from the CWD, so build a full fake scope and run it from there.
  CTRL="$TMP/ctrl"
  for d in src tests benchmarks integrations templates corpus; do
    mkdir -p "$CTRL/$d"
  done
  cp "$TMP/comment-only/FixtureA.idr" "$CTRL/src/"
  if (cd "$CTRL" && bash "$OLD" > /dev/null 2>&1); then
    echo "control FAIL: pre-fix script passed the comment-only fixture (fixture is vacuous)"
    fail=1
  else
    echo "control OK: pre-fix comment-blind script fails the comment-only fixture"
  fi
else
  echo "control SKIPPED: no differing pre-fix version on origin/main (already merged?)"
fi

if [ "$fail" -ne 0 ]; then
  echo "SELF-TEST FAIL"
  exit 1
fi
echo "SELF-TEST OK: comment-aware lint behaves per ptb#59"
