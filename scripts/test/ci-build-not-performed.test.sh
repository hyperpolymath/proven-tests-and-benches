#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# Controls for the "a skipped gate step is not a pass" rule in scripts/ci-build.sh.
# The skip decision lives in scripts/not-performed.sh so it can be fired in
# isolation (no Idris2 build needed). Every control asserts the exit code AND
# the words, so a guard that failed for the wrong reason is still caught.
#
#   1  no proven checkout (PROVEN_ROOT -> nowhere)   -> exit 2, "NOT PERFORMED"
#   2  no PROVEN_PIN                                 -> exit 2, "NOT PERFORMED"
#   3  explicit delegation (ci.yml's declaration)    -> exit 0, "DELEGATED", never "SKIPPED"
#   4  misuse (missing arguments)                    -> non-zero, never success
#   5  ci-build.sh structure: no "SKIPPED" step left, and BOTH proven steps
#      (subject report, ordering laws) route through the guard
#   6  ci.yml declares the delegation on the ci-build.sh step (and nowhere else)
#
# Exit codes: 0 every control behaved as planted; 1 at least one did not.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)" || { echo "FAIL: cannot reach repository root" >&2; exit 1; }
GUARD="$ROOT/scripts/not-performed.sh"
BUILD="$ROOT/scripts/ci-build.sh"
CI="$ROOT/.github/workflows/ci.yml"

passed=0
failed=0

# expect LABEL WANT_RC_KIND WANT_RE CMD...   (WANT_RC_KIND: <number> | nonzero)
expect() {
  local label="$1" want="$2" want_re="$3" out rc ok=0
  shift 3
  if out="$("$@" 2>&1)"; then rc=0; else rc=$?; fi
  if [ "$want" = nonzero ]; then [ "$rc" -ne 0 ] && ok=1; else [ "$rc" -eq "$want" ] && ok=1; fi
  if [ "$ok" -eq 1 ] && grep -qE -- "$want_re" <<<"$out"; then
    echo "  PASS  $label (exit $rc)"
    passed=$((passed + 1))
  else
    echo "  FAIL  $label: wanted exit $want matching /$want_re/, got exit $rc:"
    sed 's/^/        | /' <<<"$out"
    failed=$((failed + 1))
  fi
}

check() {
  local label="$1"
  shift
  if "$@"; then
    echo "  PASS  $label"
    passed=$((passed + 1))
  else
    echo "  FAIL  $label"
    failed=$((failed + 1))
  fi
}

echo "ci-build not-performed controls"


expect "1 no proven checkout is NOT PERFORMED" 2 "NOT PERFORMED: proven subject report" \
  env -u CI_BUILD_DELEGATES_PROVEN bash "$GUARD" "proven subject report" "no proven checkout found (PROVEN_ROOT=/nonexistent)"

expect "2 no PROVEN_PIN is NOT PERFORMED" 2 "NOT PERFORMED: proven ordering laws.*<unset>" \
  env -u CI_BUILD_DELEGATES_PROVEN bash "$GUARD" "proven ordering laws" "/nonexistent does not hold PROVEN_PIN '<unset>'"

expect "3 declared delegation says DELEGATED, not a skip" 0 "DELEGATED: proven subject report" \
  env CI_BUILD_DELEGATES_PROVEN=1 bash "$GUARD" "proven subject report" "no proven checkout found"
deleg_out="$(env CI_BUILD_DELEGATES_PROVEN=1 bash "$GUARD" a b 2>&1)"
check "3b delegation output never says SKIPPED" \
  bash -c '! grep -q SKIPPED <<<"$1"' _ "$deleg_out"

expect "3c a delegation value other than 1 is not delegation" 2 "NOT PERFORMED" \
  env CI_BUILD_DELEGATES_PROVEN=yes bash "$GUARD" "proven subject report" "no proven checkout found"

expect "4 missing arguments never succeed" nonzero "NOT PERFORMED" \
  env -u CI_BUILD_DELEGATES_PROVEN bash "$GUARD"

check "5a ci-build.sh has no SKIPPED step left" \
  bash -c '! grep -q "SKIPPED" "$1"' _ "$BUILD"
check "5b both proven steps route through not-performed.sh (2 call sites)" \
  bash -c '[ "$(grep -c "scripts/not-performed.sh" "$1")" -ge 2 ]' _ "$BUILD"
check "5c ci-build.sh handles a missing PROVEN_PIN file (no raw tr on it)" \
  bash -c 'grep -q "\-f integrations/proven/PROVEN_PIN" "$1"' _ "$BUILD"

check "6 ci.yml declares delegation exactly once (env on the ci-build.sh step)" \
  bash -c '[ "$(grep -c "CI_BUILD_DELEGATES_PROVEN" "$1")" -eq 1 ]' _ "$CI"

echo "ci-build not-performed controls: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
