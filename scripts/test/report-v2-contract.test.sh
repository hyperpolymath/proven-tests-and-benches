#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# Contract test: the framework's OWN run report (never a hand-built fixture) must
# be accepted by the downstream validator `proven-evidence`, and the validator
# must still refuse the shapes it exists to refuse.
#
#   usage: report-v2-contract.test.sh [report.json]
#          default report: build/report/proven-tests-report.json
#          override the validator binary with PROVEN_EVIDENCE=/path/to/bin
#
# Controls (each asserts the exit code AND the reason):
#   1  emit on the framework's real report        -> exit 0 "emitted"
#   2  check the derived summary                  -> exit 0 "matches"
#   3  NEGATIVE: the same report relabelled v1    -> exit non-zero, names schema_version
#   4  NEGATIVE: one entry with a null category   -> exit non-zero, "entries[0].category null is not a schema-v2 category"
#   5  NEGATIVE: tampered summary                 -> exit non-zero (check refuses it)
#   6  counts did not drop: >= 41 entries, all 41+ passed, tiers add up
#   7  the JSON encoder escapes control characters below U+0020 (needs idris2 + the installed package)
#   8  covered_cells equals an independent recomputation (Fixtures entries only)
#   9  NEGATIVE: a cell minted from a CannotFailByDesign entry is refused
#
# Exit codes: 0 every control behaved as planted; 1 at least one did not;
#             2 NO CHECK PERFORMED (report or validator missing). Never 0.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)" || { echo "NOT PERFORMED: cannot reach repository root" >&2; exit 2; }
REPORT="${1:-$ROOT/build/report/proven-tests-report.json}"
CRATE="$ROOT/integrations/contract/proven-tests/downstream/rust/proven-evidence"
EVIDENCE="${PROVEN_EVIDENCE:-$CRATE/target/release/proven-evidence}"

command -v jq >/dev/null 2>&1 || { echo "NOT PERFORMED: jq is required" >&2; exit 2; }
[[ -f "$REPORT" ]] || { echo "NOT PERFORMED: no framework report at $REPORT (run scripts/ci-build.sh first)" >&2; exit 2; }
if [[ ! -x "$EVIDENCE" ]]; then
  cargo build --release --manifest-path "$CRATE/Cargo.toml" >&2 \
    || { echo "NOT PERFORMED: could not build proven-evidence" >&2; exit 2; }
fi
[[ -x "$EVIDENCE" ]] || { echo "NOT PERFORMED: proven-evidence binary missing at $EVIDENCE" >&2; exit 2; }

WORK="$(mktemp -d)" || { echo "NOT PERFORMED: mktemp" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT

passed=0
failed=0

# expect LABEL WANT_RC WANT_RE CMD...
expect() {
  local label="$1" want_rc="$2" want_re="$3" out rc
  shift 3
  if out="$("$@" 2>&1)"; then rc=0; else rc=$?; fi
  if [[ "$rc" == "$want_rc" ]] && grep -qE -- "$want_re" <<<"$out"; then
    echo "  PASS  $label (exit $rc)"
    passed=$((passed + 1))
  else
    echo "  FAIL  $label: wanted exit $want_rc matching /$want_re/, got exit $rc:"
    sed 's/^/        | /' <<<"$out"
    failed=$((failed + 1))
  fi
}

echo "report-v2-contract: $REPORT"

# 1 + 2: the framework's real report is accepted, and its summary re-derives.
expect "1 emit accepts the framework's own report" 0 "emitted" \
  "$EVIDENCE" emit "$REPORT" "$WORK/summary.json"
expect "2 check agrees with the derived summary" 0 "matches the entries" \
  "$EVIDENCE" check "$REPORT" "$WORK/summary.json"

# 3: negative control — schema v1 must still be refused.
jq '.schema_version = 1' "$REPORT" > "$WORK/v1.json"
expect "3 a schema_version 1 report is refused" 2 "schema_version" \
  "$EVIDENCE" emit "$WORK/v1.json" "$WORK/v1-out.json"

# 4: negative control — the exact v1 defect (null coordinate) is refused.
jq '.entries[0].category = null' "$REPORT" > "$WORK/nullcat.json"
expect "4 a null category is refused" 1 'entries\[0\]\.category null is not a schema-v2 category' \
  "$EVIDENCE" emit "$WORK/nullcat.json" "$WORK/nullcat-out.json"

# 5: negative control — a summary that claims more than the entries ran.
jq '.passed += 1000' "$WORK/summary.json" > "$WORK/inflated.json"
expect "5 an inflated summary is refused by check" 1 "disagree|does not match|but " \
  "$EVIDENCE" check "$REPORT" "$WORK/inflated.json"

# 6: counts did not drop (41 entries / 41 passed measured on main c9926c5).
n="$(jq '.entries | length' "$REPORT")"
np="$(jq '[.entries[] | select(.result.outcome == "passed")] | length' "$REPORT")"
tiers="$(jq '.summary.actually_proven + .summary.provisionally_proven + .summary.unproven' "$REPORT")"
if [[ "$n" -ge 41 ]] && [[ "$np" -ge 41 ]] && [[ "$np" -eq "$n" ]] && [[ "$tiers" -eq "$n" ]]; then
  echo "  PASS  6 counts held: $np/$n passed, tier tally $tiers"
  passed=$((passed + 1))
else
  echo "  FAIL  6 counts: entries=$n passed=$np tiers=$tiers (want >=41, all passed, tiers = entries)"
  failed=$((failed + 1))
fi

# 8: coverage is derived independently here and must equal what the validator derives:
# distinct cells of passed entries whose fixture_obligation is Fixtures. A CannotFailByDesign
# or FixtureDebt entry covers no cell, so the framework's own report must not claim one.
want_cells="$(jq '[.entries[] | select(.result.outcome == "passed" and .fixture_obligation == "Fixtures") | [.category, .aspect]] | unique | length' "$REPORT")"
got_cells="$(jq '.summary.covered_cells' "$REPORT")"
lat_cells="$(jq '.summary.lattice_covered' "$REPORT")"
if [ "$want_cells" = "$got_cells" ] && [ "$want_cells" = "$lat_cells" ]; then
  echo "  PASS  8 covered_cells = lattice_covered = $want_cells, recomputed from Fixtures entries only"
  passed=$((passed + 1))
else
  echo "  FAIL  8 covered_cells=$got_cells lattice_covered=$lat_cells but $want_cells cell(s) have a Fixtures entry that passed"
  failed=$((failed + 1))
fi

# 9: NEGATIVE control: a report that claims a cell from a CannotFailByDesign entry (the old
# behaviour) is refused by the validator, naming covered_cells.
if [ "$(jq '[.entries[] | select(.fixture_obligation == "CannotFailByDesign" and .result.outcome == "passed")] | length' "$REPORT")" -gt 0 ]; then
  jq '.summary.covered_cells = (.summary.covered_cells + 1) | .summary.lattice_covered = (.summary.lattice_covered + 1)' "$REPORT" > "$WORK/mint.json"
  expect "9 a cell minted from a CannotFailByDesign entry is refused" 1 "covered_cells" \
    "$EVIDENCE" emit "$WORK/mint.json" "$WORK/mint-out.json"
else
  echo "  NOTE  9 the report has no passed CannotFailByDesign entry; the negative control was NOT exercised"
fi

# 7: the encoder escapes every control character below U+0020 (RFC 8259), so a
# result message holding backspace, form feed or 0x01 still yields valid JSON.
IDRIS="$(command -v idris2 || true)"
[[ -n "$IDRIS" ]] || { [[ -x "$HOME/.idris2/bin/idris2" ]] && IDRIS="$HOME/.idris2/bin/idris2"; }
if [[ -n "$IDRIS" ]]; then
  mkdir -p "$WORK/esc"
  cat > "$WORK/esc/Esc.idr" <<'IDR'
module Main
import ProvenTests.Report
main : IO ()
main = putStrLn ("\"" ++ jesc (pack [chr 8, chr 12, chr 1, chr 31, 'x', '"', '\\', '\n']) ++ "\"")
IDR
  if (cd "$WORK/esc" && "$IDRIS" -p proven-tests Esc.idr -o esc >/dev/null 2>&1) &&
     out="$("$WORK/esc/build/exec/esc" 2>&1)" &&
     jq -e '. == "\b\f\u0001\u001fx\"\\\n"' <<<"$out" >/dev/null 2>&1; then
    echo "  PASS  7 control characters below U+0020 are escaped into valid JSON"
    passed=$((passed + 1))
  else
    echo "  FAIL  7 jesc did not produce valid, exactly-escaped JSON for control characters"
    failed=$((failed + 1))
  fi
else
  echo "  NOTE  7 idris2 not found; the control-character escape control was NOT exercised"
fi

echo "report-v2-contract: $passed passed, $failed failed"
[[ "$failed" -eq 0 ]]
