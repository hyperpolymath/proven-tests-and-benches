#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Copyright (c) 2026 Jonathan D.A. Jewell (hyperpolymath) <jonathan.jewell@open.ac.uk>
#
# The ONE place a gate step that could not run is turned into an exit status.
# A skipped gate step is not a pass: it exits 2, "NO CHECK WAS PERFORMED" — the
# repository's standing three-outcome convention (0 performed and passed,
# 1 performed and failed, 2 not performed). Never 0.
#
#   usage: not-performed.sh <step> <reason>
#
# The single exception is explicit delegation. ci.yml sets
# CI_BUILD_DELEGATES_PROVEN=1 because the hosted workflow performs the proven
# steps itself, in dedicated later steps (the hard "Prove proven's vector-clock
# ordering properties at PROVEN_PIN" gate, and subject grading with its
# continue-on-error + ::warning::). Delegation prints DELEGATED (never SKIPPED)
# and names where the step runs, so it cannot be mistaken for a skip. A local
# `just ci` / bare ci-build.sh run does not set it, so it fails loudly instead.
#
# Exit codes: 2 NOT PERFORMED; 0 only when delegation is explicitly declared;
#             64 misuse (also non-zero, never success).

set -uo pipefail

if [ "$#" -ne 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "NOT PERFORMED: not-performed.sh needs <step> <reason> (misuse is not success)" >&2
  exit 64
fi
step="$1"
reason="$2"

if [ "${CI_BUILD_DELEGATES_PROVEN:-}" = "1" ]; then
  echo "--- DELEGATED: ${step} — ${reason}; performed by the dedicated ci.yml step(s), not here ---" >&2
  exit 0
fi

echo "--- NOT PERFORMED: ${step} — ${reason} ---" >&2
echo "    A skipped gate step is not a pass. Check out proven (set PROVEN_ROOT) at the" >&2
echo "    commit in integrations/proven/PROVEN_PIN and re-run. Exit 2 = no check performed." >&2
exit 2
