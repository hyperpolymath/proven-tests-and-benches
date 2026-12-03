#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# The honesty lint: fail if any proof escape hatch appears in Idris2 sources.
#
# COMMENT-AWARE since ptb#59: the scan runs over comment-stripped copies of
# the sources (scripts/idris2-strip-comments.awk), so a banned token QUOTED in a
# `--`, `|||` or `{- -}` comment does not fire, while a real use in code does.
# Both arms are demonstrated by scripts/test-check-escape-hatches.sh.
#
# WHY THIS IS A SCRIPT AND NOT TWO COPIES OF A GREP
# -------------------------------------------------
# Until 2026-08-07 this check existed twice — once in `Justfile:lint` and once
# inline in `.github/workflows/ci.yml` — and BOTH copies grepped only four of
# the six patterns that `.machine_readable/descriptiles/AGENTIC.a2ml` bans. `idris_crash`
# and hole syntax (`?name`) were prohibited by the manifest and matched by
# neither gate. Two copies of a rule drift from the rule and from each other;
# there is now one copy, and both callers invoke it.
#
# Exit codes follow the check-toolchain-pins.sh convention:
#   0  no escape hatches found
#   1  at least one escape hatch found
#   2  the scan could not be performed (a skip is NOT a pass)

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STRIP_AWK="$SCRIPT_DIR/idris2-strip-comments.awk"

if [[ "$#" -gt 0 ]]; then
  # Test hook: scripts/test-check-escape-hatches.sh scans fixture trees.
  SCOPE=("$@")
else
  SCOPE=(src tests benchmarks integrations templates corpus)
fi

# Keep in lockstep with AGENTIC.a2ml `banned-proof-escape-hatches`.
# `?hole` is matched as Idris2 hole syntax generally — `?` followed by an
# identifier, in term position — not as the literal string "?hole".
LITERAL_PATTERNS='believe_me|assert_total|assert_smaller|%partial|%default (partial|covering)|unsafePerformIO|idris_crash'
# A `partial` modifier on a declaration opts that function out of totality
# checking.
PARTIAL_DECL='^[[:space:]]*((public )?export[[:space:]]+|private[[:space:]]+)?partial([[:space:]]|$)'
# Function-level `covering` is the honest marker for an I/O entry point that
# reads files (readFile consumes fuel until EOF); the totality checker still
# verifies coverage. It is NOT allowed anywhere else, because it is also a hole
# in the proof tier: an erased proof term may cite a non-terminating `covering`
# theorem from inside a `covering` function, and nothing else would object.
# So every `covering` declaration must be one of the exact file:function pairs
# below; a new one, even in an allowlisted file, fails the lint.
COVERING_DECL='^[[:space:]]*((public )?export[[:space:]]+|private[[:space:]]+)?covering([[:space:]]|$)'
COVERING_ALLOWED=(
  src/ProvenTests/Meta.idr:metaFailingSuiteDetected
  src/ProvenTests/Meta.idr:metaNegativeCell
  integrations/proven/src/ProvenSubject/Main.idr:readRequired
  integrations/proven/src/ProvenSubject/Main.idr:readOwed
  integrations/proven/src/ProvenSubject/Main.idr:runReport
  integrations/proven/src/ProvenSubject/Main.idr:main
  corpus/provenance/reflexive/cancelled-gate-void/Test.idr:main
  corpus/provenance/reflexive/setup-failure-reported-as-subject-failure/Test.idr:main
  corpus/provenance/reflexive/skipped-mandatory-reported-as-pass/Test.idr:main
  corpus/provenance/reflexive/proof-claim-without-prover/Test.idr:main
)
HOLE_PATTERN='(^|[[:space:](=,[])\?[a-zA-Z_][a-zA-Z0-9_'"'"']*'

missing=0
for dir in "${SCOPE[@]}"; do
  if [[ ! -d "$dir" ]]; then
    echo "check-escape-hatches: scope directory '$dir' does not exist" >&2
    missing=1
  fi
done
if [[ "$missing" -ne 0 ]]; then
  echo "FAIL: NO SCAN WAS PERFORMED — the scan scope is incomplete." >&2
  echo "      A missing directory is not a clean result." >&2
  exit 2
fi

if [[ ! -r "$STRIP_AWK" ]]; then
  echo "FAIL: NO SCAN WAS PERFORMED — comment stripper '$STRIP_AWK' is missing." >&2
  exit 2
fi

echo "Scanning for proof escape hatches in: ${SCOPE[*]} (comments stripped)"

# Enumerate before checking. Process substitutions hide find's exit status.
no_scan() {
  echo "FAIL: NO SCAN WAS PERFORMED — $*" >&2
  exit 2
}
scratch=$(mktemp -d) || no_scan "cannot create a temporary directory"
trap 'rm -rf -- "$scratch"' EXIT
find "${SCOPE[@]}" -type f -name '*.idr' -print0 > "$scratch/files" ||
  no_scan "cannot enumerate the source files"
[[ -s "$scratch/files" ]] || no_scan "no Idris2 sources in scope"

# Reuse one scratch file. Source paths (including absolute paths and '..')
# are used only for reading and diagnostics, never as output paths.
hits=0
while IFS= read -r -d '' file; do
  awk -f "$STRIP_AWK" < "$file" > "$scratch/source" ||
    no_scan "cannot strip comments from $file"

  # Diagnostics go to a file so an awk I/O error cannot be mistaken for
  # either a clean scan or a policy finding.
  SOURCE_PATH="$file" HOLES="$HOLE_PATTERN" awk \
    -v literals="$LITERAL_PATTERNS" -v partial="$PARTIAL_DECL" \
    -v covering="$COVERING_DECL" -v allowed="${COVERING_ALLOWED[*]}" '
    BEGIN {
      path = ENVIRON["SOURCE_PATH"]
      split(allowed, entries, " ")
      for (i in entries) approved[entries[i]] = 1
    }
    function checkCovering(name) {
      if (!((path ":" name) in approved))
        print path ":" coveringLine ": covering " name " is not on the I/O allowlist"
    }
    {
      if (coveringLine) {
        decl = $0
        sub(/^[[:space:]]*/, "", decl)
        sub(/[[:space:]:].*$/, "", decl)
        checkCovering(decl)
        coveringLine = 0
      }
      if ($0 ~ literals || $0 ~ ENVIRON["HOLES"] || $0 ~ partial)
        print path ":" NR ":" $0
      if ($0 ~ covering) coveringLine = NR
      if (/^%default total([[:space:]]|$)/) total = 1
    }
    END {
      if (coveringLine) checkCovering("")
      if (!total) print path ": missing " required
    }
  ' required="'%default total'" "$scratch/source" > "$scratch/findings" ||
    no_scan "cannot inspect $file"
  if [[ -s "$scratch/findings" ]]; then
    cat "$scratch/findings" || no_scan "cannot read diagnostics for $file"
    hits=1
  fi
done < "$scratch/files"

if [[ "$hits" -ne 0 ]]; then
  echo
  echo "FAIL: proof escape hatch found. Actually-Proven content may not use these."
  echo "      Banned: believe_me, assert_total, assert_smaller, %partial,"
  echo "              %default partial|covering, partial declarations,"
  echo "              covering outside the I/O allowlist,"
  echo "              unsafePerformIO, idris_crash, and hole syntax (?name)."
  echo "      Required: '%default total' in every .idr file."
  echo "      (Comments are stripped before matching: quoting a banned token in"
  echo "       a comment is documentation, not use — ptb#59.)"
  exit 1
fi

echo "OK: no proof escape hatches in ${SCOPE[*]}"
