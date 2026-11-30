#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# Controls for kit/run (layer-2 contract, proven-cicd-and-workflows
# docs/design/LAYER2-CONTRACT.adoc). Silence and firing fixtures are BUILT HERE at
# test time (no committed binaries). Each control asserts the exit status AND the
# report members, so a kit that fails for the wrong reason is still caught.
#
#   1  unsupported category                 -> exit 2, not_performed=true
#   2  unknown/malformed category id        -> exit 2 (never 0)
#   3  unsupported language                 -> exit 2
#   4  passing contract (silence)           -> exit 0, executed>0, failed=0, not_performed=false
#   5  deliberately failing contract        -> exit 1, failed>0
#   6  zero checks (declared dir is empty)  -> exit 2, NOT 0 (vacuous)
#   7  no contracts declared at all         -> exit 2 (missing input)
#   8  missing compiler (CC unusable)       -> exit 2, not exit 1
#   9  mixed pass+fail                      -> exit 1, executed = passed + failed = 2
#  10  report is written ONLY to --report   -> nothing else appears under the work dir
#  11  every report satisfies section 3 of the contract (mirrored here in jq)
#  13  a check with a missing member file makes the whole run exit 2 (LAYER2-CONTRACT 2.1)
#  12  if PROVEN_KIT_RUN is set (layer 3's scripts/proven-kit-run.sh from the cicd
#      checkout of PR #205) the real consumer accepts pass, fail and not-performed
#
# Exit codes: 0 every control behaved as planted; 1 at least one did not;
#             2 NO CHECK WAS PERFORMED (cc, ar or jq missing). Never 0.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)" || { echo "NOT PERFORMED: cannot reach repository root" >&2; exit 2; }
KIT="$ROOT/kit/run"
for tool in cc ar jq; do
  command -v "$tool" >/dev/null 2>&1 || { echo "NOT PERFORMED: $tool is required" >&2; exit 2; }
done
[ -x "$KIT" ] || { echo "NOT PERFORMED: $KIT is missing or not executable" >&2; exit 2; }

WORK="$(mktemp -d)" || { echo "NOT PERFORMED: mktemp" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT

passed=0
failed=0

ok()  { echo "  PASS  $1"; passed=$((passed + 1)); }
bad() { echo "  FAIL  $1"; failed=$((failed + 1)); }

# make_contract DIR MAGIC_IN_LIB: a c-abi contract. The consumer asserts the
# header's CONTRACT_MAGIC (7); the library returns MAGIC_IN_LIB. 7 = silence
# (passes), anything else = firing (the executed consumer rejects the contract).
make_contract() {
  local dir="$1" magic="$2"
  mkdir -p "$dir"
  cat > "$dir/header.h" <<'H'
#ifndef FIXTURE_H
#define FIXTURE_H
#define CONTRACT_MAGIC 7
int contract_magic(void);
#endif
H
  printf '#include "header.h"\nint contract_magic(void) { return %s; }\n' "$magic" > "$dir/implementation.c"
  cat > "$dir/consumer.c" <<'C'
#include "header.h"
_Static_assert(CONTRACT_MAGIC == 7, "header contract drift");
int main(void) { return contract_magic() == CONTRACT_MAGIC ? 0 : 1; }
C
  cc -std=c11 -I"$dir" -c "$dir/implementation.c" -o "$dir/implementation.o" || return 1
  ar rcs "$dir/lib.a" "$dir/implementation.o" || return 1
  rm -f "$dir/implementation.c" "$dir/implementation.o"
}

# run_kit NAME RC_VAR... : runs kit/run, leaving $rc and $REPORT set.
run_kit() {
  REPORT="$WORK/report-$1.json"
  shift
  rc=0
  "$KIT" "$@" --report "$REPORT" > "$WORK/last.out" 2>&1 || rc=$?
}

# member EXPR: jq a member of the last report.
member() { jq -r "$1" "$REPORT" 2>/dev/null; }

# expect LABEL WANT_RC JQ_PREDICATE : exit status AND a report predicate.
expect() {
  local label="$1" want="$2" pred="$3"
  if [ "$rc" -eq "$want" ] && [ "$(member "$pred")" = true ]; then
    ok "$label (exit $rc)"
  else
    bad "$label: wanted exit $want and $pred, got exit $rc:"
    sed 's/^/        | /' "$WORK/last.out"
    jq -c . "$REPORT" 2>/dev/null | sed 's/^/        | report: /'
  fi
}

# The contract's section 3, mirrored (the contract is the single place the names live).
section3() {
  jq -e --arg cat "$1" --arg lang "$2" '
    type == "object" and .schema == "proven/test-report/v2"
    and .category == $cat and .lang == $lang
    and ([.executed, .passed, .failed, .skipped] | all(type == "number" and . == floor and . >= 0))
    and (.not_performed | type) == "boolean"
    and .executed == (.passed + .failed)' "$3" >/dev/null 2>&1
}

echo "kit/run controls"

# Fixtures.
make_contract "$WORK/good/.proven-kit/contract/c-abi/silence" 7 || { echo "NOT PERFORMED: cannot build the silence fixture" >&2; exit 2; }
make_contract "$WORK/bad/.proven-kit/contract/c-abi/firing" 99 || { echo "NOT PERFORMED: cannot build the firing fixture" >&2; exit 2; }
make_contract "$WORK/mixed/.proven-kit/contract/c-abi/a-silence" 7 || exit 2
make_contract "$WORK/mixed/.proven-kit/contract/c-abi/b-firing" 99 || exit 2
mkdir -p "$WORK/empty/.proven-kit/contract/c-abi" "$WORK/none"

# 1-3: not performed.
run_kit unsupported regression --lang c --root "$WORK/good"
expect "1 unsupported category exits 2, never 0" 2 '.not_performed == true and .executed == 0'
run_kit bogus 'NOT/A/CATEGORY' --lang c --root "$WORK/good"
[ "$rc" -eq 2 ] && ok "2 a malformed category id exits 2 (exit $rc)" || bad "2 malformed category id exited $rc"
run_kit lang contract --lang rust --root "$WORK/good"
expect "3 unsupported language exits 2" 2 '.not_performed == true'

# 4: silence — a passing contract.
run_kit pass contract --lang c --root "$WORK/good"
expect "4 passing contract exits 0 with executed > 0" 0 '.executed > 0 and .failed == 0 and .not_performed == false'
section3 contract c "$REPORT" && ok "4b passing report satisfies section 3" || bad "4b passing report breaks section 3"

# 5: firing — a deliberately failing contract.
run_kit fail contract --lang c --root "$WORK/bad"
expect "5 failing contract exits 1 with failed > 0" 1 '.failed > 0 and .not_performed == false and .executed == (.passed + .failed)'

# 6-8: void.
run_kit zero contract --lang c --root "$WORK/empty"
expect "6 zero checks exits 2, not 0" 2 '.executed == 0 and .not_performed == true'
run_kit none contract --lang c --root "$WORK/none"
expect "7 no declared contracts exits 2" 2 '.not_performed == true'
rc=0
CC=nonexistent_c_compiler "$KIT" contract --lang c --root "$WORK/good" --report "$WORK/report-nocc.json" > "$WORK/last.out" 2>&1 || rc=$?
REPORT="$WORK/report-nocc.json"
expect "8 a missing compiler exits 2, not 1" 2 '.not_performed == true'

# 9: mixed.
run_kit mixed contract --lang c --root "$WORK/mixed"
expect "9 mixed exits 1 with executed = passed + failed = 2" 1 '.executed == 2 and .passed == 1 and .failed == 1'

# 13 (LAYER2-CONTRACT 2.1): a check that cannot run because a member file is missing
# makes the WHOLE run exit 2; the passing check beside it must not be reported as a pass.
make_contract "$WORK/partial/.proven-kit/contract/c-abi/a-ok" 7 || exit 2
make_contract "$WORK/partial/.proven-kit/contract/c-abi/b-nofile" 7 || exit 2
rm -f "$WORK/partial/.proven-kit/contract/c-abi/b-nofile/consumer.c"
run_kit partial contract --lang c --root "$WORK/partial"
expect "13 a missing member file makes the whole run exit 2 (no partial pass)" 2 '.not_performed == true and .passed == 1'

# 10: only --report is written.
before="$(find "$WORK/good" -type f | LC_ALL=C sort | sha256sum)"
run_kit conf contract --lang c --root "$WORK/good"
after="$(find "$WORK/good" -type f | LC_ALL=C sort | sha256sum)"
[ "$before" = "$after" ] && ok "10 the subject root is not written to" || bad "10 kit/run wrote into the subject root"

# 11: every report satisfies section 3 (including the not-performed ones).
for r in "$WORK"/report-*.json; do
  c="$(jq -r .category "$r")"; l="$(jq -r .lang "$r")"
  if section3 "$c" "$l" "$r"; then :; else bad "11 $(basename "$r") breaks section 3"; fi
done
ok "11 all $(find "$WORK" -maxdepth 1 -name 'report-*.json' | wc -l | tr -d ' ') reports checked against section 3"

# 12: the real layer-3 consumer, when its checkout is supplied.
if [ -n "${PROVEN_KIT_RUN:-}" ]; then
  [ -f "$PROVEN_KIT_RUN" ] || { bad "12 PROVEN_KIT_RUN=$PROVEN_KIT_RUN does not exist"; }
  l3() { local want="$1" label="$2" r=0; shift 2; bash "$PROVEN_KIT_RUN" "$ROOT" "$@" > "$WORK/l3.out" 2>&1 || r=$?; [ "$r" -eq "$want" ] && ok "12 layer 3: $label (exit $r)" || { bad "12 layer 3: $label: wanted $want got $r"; sed 's/^/        | /' "$WORK/l3.out"; }; }
  l3 0 "passing contract is accepted" contract c "$WORK/good" "$WORK/l3-pass.json"
  l3 1 "failing contract is a failure" contract c "$WORK/bad" "$WORK/l3-fail.json"
  l3 2 "unsupported category is not performed" regression c "$WORK/good" "$WORK/l3-unsup.json"
  l3 2 "vacuous run is not performed" contract c "$WORK/empty" "$WORK/l3-empty.json"
else
  echo "  NOTE  12 layer-3 consumer NOT exercised (set PROVEN_KIT_RUN=<cicd>/scripts/proven-kit-run.sh); section 3 is mirrored in jq above"
fi

echo "kit/run controls: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
