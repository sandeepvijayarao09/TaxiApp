#!/usr/bin/env bash
#
# Pull this repository's CI history out of GitHub Actions and write it as a
# flat CSV: one row per job, per run.
#
# A dashboard is only as good as the thing that refreshes it. This is that
# thing — so the numbers can be regenerated instead of being a screenshot of
# one afternoon.
#
#   ./Scripts/build-health.sh                      # last 40 CI runs → build-health.csv
#   ./Scripts/build-health.sh 100 out.csv          # last 100 CI runs → out.csv
#   ./Scripts/build-health.sh 40 - | column -ts,   # straight to the terminal
#   ./Scripts/build-health.sh 40 out.csv all.yml   # a different workflow
#
# Only one workflow, `ci.yml` by default. The first version of this had no
# filter at all, and `gh run list` returns every workflow in the repository —
# which meant the dashboard counted the workflow that builds the dashboard.
# Those runs take about 40 seconds and essentially never fail, so they pulled
# the median wall time down and the green rate up. A dashboard that measures
# its own refreshes is measuring the wrong thing, and it flatters itself while
# doing it.
#
# An allow-list of one, rather than a deny-list of "everything except the
# dashboard": a deny-list is correct until someone adds a workflow and forgets
# to update it, and then it is quietly wrong in the same direction.
#
# Needs: gh (authenticated), jq.

set -euo pipefail

LIMIT="${1:-40}"
OUT="${2:-build-health.csv}"
WORKFLOW="${3:-ci.yml}"

command -v gh >/dev/null || { echo "gh is not installed" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq is not installed" >&2; exit 1; }

REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
echo "reading up to $LIMIT runs of $WORKFLOW from $REPO" >&2

# Both temp files are named before the trap is set. The other order looks
# tidier and is wrong: if the second mktemp fails, `set -e` exits, the trap
# fires, and `set -u` kills it on the variable that was never assigned — so
# the cleanup you wrote is the thing that breaks the error path.
runs=""
rows=""
trap 'rm -f "$runs" "$rows"' EXIT
runs=$(mktemp)
rows=$(mktemp)

# --workflow takes the file name rather than the display `name:`, so renaming
# the workflow in the YAML does not silently empty this dashboard.
gh run list --workflow "$WORKFLOW" --limit "$LIMIT" \
  --json databaseId,displayTitle,headSha,conclusion,event,createdAt > "$runs"

count=$(jq length "$runs")
[ "$count" -gt 0 ] || { echo "no runs found for workflow $WORKFLOW" >&2; exit 1; }
echo "found $count runs; fetching jobs" >&2

# One call per run. GitHub has no bulk jobs endpoint, so this is the cost.
: > "$rows"
for id in $(jq -r '.[].databaseId' "$runs"); do
  gh api "repos/$REPO/actions/runs/$id/jobs" \
    --jq ".jobs[] | {run: $id, name, conclusion, started: .started_at, completed: .completed_at}" \
    >> "$rows" 2>/dev/null || echo "  (run $id returned no jobs)" >&2
done

render() {
  jq -s -r --slurpfile runs "$runs" '
    ($runs[0] | map({key: (.databaseId|tostring), value: .}) | from_entries) as $r
    | ["run_id","commit","title","event","run_conclusion","run_created",
       "job","job_conclusion","duration_s"],
      ( .[]
        | select(.started != null and .completed != null)
        | ($r[(.run|tostring)]) as $m
        | [ .run, $m.headSha[0:7], $m.title // $m.displayTitle, $m.event,
            $m.conclusion, $m.createdAt,
            .name, .conclusion,
            ((.completed|fromdate) - (.started|fromdate)) ]
      )
    | @csv' "$rows"
}

if [ "$OUT" = "-" ]; then
  render
else
  render > "$OUT"
  echo "wrote $(( $(wc -l < "$OUT") - 1 )) job rows to $OUT" >&2
fi

# A quick read on the way out, so running this tells you something even if you
# never open the CSV.
{
  echo
  echo "median seconds per job (successful runs only):"
  # A true median: with an even count, the mean of the two middle values.
  # The obvious $d[length/2|floor] takes the upper middle instead, which makes
  # this line disagree with the page render-health.py draws from the very same
  # CSV. Three implementations of one number is already two too many; the least
  # they can do is agree.
  jq -s -r '
    map(select(.conclusion == "success" and .started and .completed)
        | {name, d: ((.completed|fromdate) - (.started|fromdate))})
    | group_by(.name)[]
    | (map(.d) | sort) as $d
    | ($d | length) as $n
    | (if $n % 2 == 1 then $d[($n / 2 | floor)]
       else ($d[$n / 2 - 1] + $d[$n / 2]) / 2 end) as $med
    | "  \(.[0].name): \($med)s   (n=\($n), worst \($d | max)s)"
  ' "$rows"
} >&2
