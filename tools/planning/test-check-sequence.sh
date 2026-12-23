#!/usr/bin/env bash
# Tests for check-sequence.sh (#308) with a fake `gh`: one case per mismatch rule, and a clean table;
# and for the §6 demo map check (#332) against a fake demo folder, in both directions.
# Needs no network. Usage: test-check-sequence.sh
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
failures=0
ok()   { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; failures=$((failures + 1)); }

work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
# Fake gh: `gh issue view N ...` prints the "STATE REASON" line stored for issue N.
cat > "$work/gh" <<'GH'
#!/usr/bin/env bash
cat "$(dirname "$0")/issues/$3"
GH
chmod +x "$work/gh"
mkdir "$work/issues"
issue() { echo "$2" > "$work/issues/$1"; }
issue 1 "OPEN "; issue 2 "CLOSED COMPLETED"; issue 3 "CLOSED NOT_PLANNED"; issue 4 "OPEN "

demos=()     # §6 rows written by table(): folder names
mkdir "$work/demo"
table() { # rows "ID|issue|status"
	{ echo "## 3. Task order and status"; echo; echo "| # | Task | Issue | Depends on | Status |"; echo "|---|---|---|---|---|"
	  local n=1; for r in "$@"; do IFS='|' read -r id num status <<<"$r"; echo "| $n | **$id** Title | #$num | — | $status |"; n=$((n + 1)); done
	  echo; echo "## 4. Dependency graph"; echo "| 9 | **X-99** Not a status row | #1 | — | Done |"
	  echo; echo "## 6. Demos"; echo; echo "| Folder | Shows | Delivered by |"; echo "|---|---|---|"
	  local d; for d in "${demos[@]}"; do echo "| \`demo/$d/\` | something | A-01 |"; done
	  echo; echo "## 7. Legacy issues"; echo "| \`demo/outside/\` | not a demo row | — |"; } > "$work/SEQUENCE.md"
}
run() { COHORS_DEMO_DIR="$work/demo" GH="$work/gh" "$here/check-sequence.sh" "$work/SEQUENCE.md" 2>/dev/null; }
expect() { # name, expected exit code, expected output substring, rows...
	local name="$1" code="$2" text="$3"; shift 3
	table "$@"; local out; out="$(run)"; local rc=$?
	if [[ $rc -eq $code && "$out" == *"$text"* ]]; then ok "$name"; else fail "$name (exit $rc: $out)"; fi
}

expect "agreeing rows pass"            0 ""                                  "A-01|2|Done" "A-02|1|Ready" "A-03|4|Blocked" "A-04|3|Cancelled"
expect "Done but open"                 1 "A-01 (#1): Done but the issue is open"                       "A-01|1|Done"
expect "Blocked but completed"         1 "A-01 (#2): Blocked but the issue is closed as completed"     "A-01|2|Blocked"
expect "Ready but completed"           1 "A-01 (#2): Ready but the issue is closed as completed"       "A-01|2|Ready"
expect "Cancelled but completed"       1 "A-01 (#2): Cancelled but the issue is closed as completed"   "A-01|2|Cancelled"
expect "not planned but not Cancelled" 1 "A-01 (#3): Done but the issue is closed as not planned"      "A-01|3|Done"
expect "rows outside §3 are ignored"   0 "All 1 rows agree"                  "A-01|2|Done"
table "A-01|5|Done"; COHORS_DEMO_DIR="$work/demo" GH="$work/gh" "$here/check-sequence.sh" "$work/SEQUENCE.md" >/dev/null 2>&1
[[ $? -eq 2 ]] && ok "an unreadable issue is an error" || fail "an unreadable issue is an error"

# Demo map (§6) against the fake demo folder.
demo() { mkdir -p "$work/demo/$1"; touch "$work/demo/$1/demo_entry.tres"; }
demo alpha; demo beta; mkdir "$work/demo/common"   # common/ has no demo_entry.tres and needs no row
demos=(alpha beta)
expect "a matching demo map passes"    0 "The §6 demo map matches"           "A-01|2|Done"
demos=(alpha beta gamma)
expect "a row without a folder"        1 "demo/gamma/: in the §6 table but the folder does not exist" "A-01|2|Done"
demos=(alpha beta common)
expect "a row without a demo_entry"    1 "demo/common/: in the §6 table but has no demo_entry.tres"    "A-01|2|Done"
demos=(alpha)
expect "a demo folder without a row"   1 "demo/beta/: has a demo_entry.tres but no row in the §6 table" "A-01|2|Done"
demos=(alpha beta)
expect "both checks report together"   1 "A-01 (#1): Done but the issue is open"                       "A-01|1|Done"
demos=(alpha)
expect "both checks report together (demo)" 1 "demo/beta/: has a demo_entry.tres but no row"           "A-01|1|Done"

((failures == 0)) || { echo "$failures failure(s)"; exit 1; }
