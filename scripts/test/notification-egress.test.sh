#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
# SPDX-FileCopyrightText: 2026 Hyperpolymath contributors
# Detect a template sweep that removes containment from the SMTP job.
set -euo pipefail

workflow=${1:-.github/workflows/push-email-notify.yml}
for tool in yq jq; do
  command -v "$tool" >/dev/null || { echo "Cannot inspect workflow without $tool" >&2; exit 2; }
done
job=$(yq -o=json '.jobs.notify' "$workflow") || exit 2
# Match the existing credential-bearing step and the two controls that precede it.
expected_endpoints="github.com:443 release-assets.githubusercontent.com:443 \${{ secrets.SMTP_HOST }}:\${{ secrets.SMTP_PORT || '465' }}"
if ! jq -e --arg endpoints "$expected_endpoints" '
  .steps as [$filter, $ready, $send] |
  (.steps | length == 3) and
  ($filter.uses | test("^step-security/harden-runner@[a-f0-9]{40}$")) and
  ($filter.with."egress-policy" == "block") and
  ($filter.with."allowed-endpoints" == $endpoints) and
  ($filter."continue-on-error" != true) and
  ($ready."continue-on-error" != true) and
  ($ready.run | split("\n") | map(select(length > 0)) == [
    "systemctl is-active --quiet agent.service",
    "grep -qxF Initialized /home/agent/agent.status",
    "jq -e \u0027.egress_policy == \"block\"\u0027 /home/agent/agent.json > /dev/null"
  ]) and
  ($send.uses | test("^hyperpolymath/smtp-notify-action@[a-f0-9]{40}$")) and
  ([$filter, $ready, $send] | all(has("if") | not))
' <<< "$job" >/dev/null; then
  echo 'SMTP notification workflow no longer enforces the verified outbound policy' >&2
  exit 1
fi
