#!/usr/bin/env bash
# Compares the Status column of the task tables in docs/planning/execution/SEQUENCE.md (§3) with the
# GitHub issues they name (#308). Prints every mismatch and exits 1 if there is one:
#   - Done, but the issue is open;
#   - Blocked or Ready, but the issue is closed as completed;
#   - Cancelled, but the issue is closed as completed;
#   - the issue is closed as not planned, but the row is not Cancelled.
# Runs locally and needs an authenticated `gh`; it is not part of CI.
# Usage: check-sequence.sh [SEQUENCE.md]
# Environment: COHORS_REPO (default rluders/cohors); GH (default gh), the command used for
# `gh issue view N --repo R --json state,stateReason`.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
sequence="${1:-$root/docs/planning/execution/SEQUENCE.md}"
repo="${COHORS_REPO:-rluders/cohors}"
gh="${GH:-gh}"

# Rows of §3: "| # | **ID** title | #N | depends on | Status |". Prints "ID N Status".
rows="$(awk -F'|' '
	/^## 3\./ { in_tables = 1; next }
	/^## / { in_tables = 0 }
	in_tables && /^\|/ {
		issue = $4; gsub(/[[:space:]]/, "", issue)
		if (issue !~ /^#[0-9]+$/) next
		status = $(NF - 1); gsub(/^[[:space:]]+|[[:space:]]+$/, "", status)
		id = $3
		if (match(id, /\*\*[^*]+\*\*/)) id = substr(id, RSTART + 2, RLENGTH - 4)
		else { gsub(/^[[:space:]]+|[[:space:]]+$/, "", id) }
		print id, substr(issue, 2), status
	}' "$sequence")"
if [[ -z "$rows" ]]; then
	echo "No task rows with an issue number found in $sequence" >&2
	exit 2
fi

mismatches=0
checked=0
while read -r id number status; do
	if ! state="$("$gh" issue view "$number" --repo "$repo" --json state,stateReason \
		--jq '.state + " " + (.stateReason // "")')"; then
		echo "$id (#$number): could not read the issue" >&2
		exit 2
	fi
	read -r issue_state reason <<<"$state"
	checked=$((checked + 1))
	problem=""
	if [[ "$status" == "Done" && "$issue_state" == "OPEN" ]]; then
		problem="Done but the issue is open"
	elif [[ ("$status" == "Blocked" || "$status" == "Ready") && "$issue_state" == "CLOSED" && "$reason" == "COMPLETED" ]]; then
		problem="$status but the issue is closed as completed"
	elif [[ "$status" == "Cancelled" && "$issue_state" == "CLOSED" && "$reason" == "COMPLETED" ]]; then
		problem="Cancelled but the issue is closed as completed"
	elif [[ "$status" != "Cancelled" && "$issue_state" == "CLOSED" && "$reason" == "NOT_PLANNED" ]]; then
		problem="$status but the issue is closed as not planned"
	fi
	if [[ -n "$problem" ]]; then
		echo "$id (#$number): $problem"
		mismatches=$((mismatches + 1))
	fi
done <<<"$rows"

if ((mismatches > 0)); then
	echo "$mismatches of $checked rows disagree with GitHub ($repo)." >&2
	exit 1
fi
echo "All $checked rows agree with GitHub ($repo)."
