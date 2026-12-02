#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# Controls for the two taxonomy vocabularies (docs/TAXONOMY-VERSION-BOUNDARY.adoc).
# Schema v2 is IMMUTABLE (17 categories x 14 aspects = 238 cells); schema v3 is its
# successor with category 18, "Coupling" (standards TESTING-TAXONOMY.adoc, "18.
# Coupling / Drift-freedom Tests"), appended with no renumbering. The wire id used
# by the kit is `coupling`; the label here follows v2's convention of the heading's
# first segment ("Contract" for "Contract / Invariant").
#
#   1  v3 has exactly 18 distinct category labels and 14 distinct aspect labels
#   2  v3.schema_version is 3; v2.schema_version is still 2
#   3  v2 still has exactly 17 categories, 14 aspects, and does NOT contain "Coupling"
#   4  v3's first 17 categories equal v2's, in the same order (no renumbering)
#   5  v3's 18th category is "Coupling", and it is the only addition
#   6  v3's aspects equal v2's, in the same order
#   7  NEGATIVE: a v3 file missing category 18 is caught by control 1's predicate
#   8  NEGATIVE: a v2 file that had Coupling smuggled in is caught by control 3's predicate
#
# Exit codes: 0 every control behaved as planted; 1 at least one did not;
#             2 NO CHECK WAS PERFORMED (jq or a taxonomy file missing). Never 0.

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)" || { echo "NOT PERFORMED: cannot reach repository root" >&2; exit 2; }
DIR="$ROOT/integrations/contract/proven-tests"
V2="$DIR/taxonomy-v2.json"
V3="$DIR/taxonomy-v3.json"
command -v jq >/dev/null 2>&1 || { echo "NOT PERFORMED: jq is required" >&2; exit 2; }
for f in "$V2" "$V3"; do
  [ -f "$f" ] || { echo "NOT PERFORMED: $f is missing" >&2; exit 2; }
done

WORK="$(mktemp -d)" || { echo "NOT PERFORMED: mktemp" >&2; exit 2; }
trap 'rm -rf "$WORK"' EXIT

passed=0
failed=0

# holds LABEL FILE JQ_PREDICATE: the predicate must evaluate to true.
holds() {
  local label="$1" file="$2" pred="$3" got
  got="$(jq -r "$pred" "$file" 2>&1)"
  if [ "$got" = true ]; then
    echo "  PASS  $label"
    passed=$((passed + 1))
  else
    echo "  FAIL  $label: predicate gave '$got'"
    failed=$((failed + 1))
  fi
}

# refuses LABEL FILE JQ_PREDICATE: the predicate must evaluate to false (the planted
# defect is detected), proving the predicate can fail.
refuses() {
  local label="$1" file="$2" pred="$3" got
  got="$(jq -r "$pred" "$file" 2>&1)"
  if [ "$got" = false ]; then
    echo "  PASS  $label"
    passed=$((passed + 1))
  else
    echo "  FAIL  $label: the planted defect was NOT caught (predicate gave '$got')"
    failed=$((failed + 1))
  fi
}

P_V3_COUNTS='((.categories | unique | length) == 18) and (.categories | length) == 18 and ((.aspects | unique | length) == 14) and (.aspects | length) == 14'
P_V2_PINNED='((.categories | length) == 17) and ((.categories | unique | length) == 17) and ((.aspects | length) == 14) and ((.categories | index("Coupling")) == null)'

echo "taxonomy version controls"

holds "1 v3 has 18 distinct categories and 14 distinct aspects" "$V3" "$P_V3_COUNTS"
holds "2a v3 schema_version is 3" "$V3" '.schema_version == 3'
holds "2b v2 schema_version is still 2" "$V2" '.schema_version == 2'
holds "3 v2 still has exactly 17 categories, 14 aspects, no Coupling" "$V2" "$P_V2_PINNED"

jq -n --slurpfile a "$V2" --slurpfile b "$V3" \
  '{v2: $a[0], v3: $b[0]}' > "$WORK/both.json"
holds "4 v3's first 17 categories equal v2's, same order (no renumbering)" "$WORK/both.json" \
  '.v3.categories[0:17] == .v2.categories'
holds "5 v3's 18th category is Coupling, the only addition" "$WORK/both.json" \
  '(.v3.categories[17] == "Coupling") and ((.v3.categories | length) - (.v2.categories | length) == 1)'
holds "6 v3's aspects equal v2's, same order" "$WORK/both.json" '.v3.aspects == .v2.aspects'

jq '.categories |= .[0:17]' "$V3" > "$WORK/v3-missing-18.json"
refuses "7 a v3 file missing category 18 is caught" "$WORK/v3-missing-18.json" "$P_V3_COUNTS"
jq '.categories += ["Coupling"]' "$V2" > "$WORK/v2-smuggled.json"
refuses "8 a v2 file with Coupling smuggled in is caught" "$WORK/v2-smuggled.json" "$P_V2_PINNED"

echo "taxonomy version controls: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
