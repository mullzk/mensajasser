#!/usr/bin/env bash
# Opens or updates one issue per pinned tool when a newer release is
# available in the line the project follows. Set DRY_RUN=1 to only print.
set -euo pipefail

label=runtime-version

latest_in_line() {
  local tool=$1 pinned=$2
  case $tool in
    ruby | python) mise latest "$tool@$(cut -d. -f1-2 <<<"$pinned")" ;;
    node) mise latest "$tool@${pinned%%.*}" ;;
    uv | biome) mise latest "$tool" ;;
    *)
      echo "no rule for $tool" >&2
      return 1
      ;;
  esac
}

is_newer() {
  [[ $1 != "$2" && $(printf '%s\n' "$1" "$2" | sort -V | tail -1) == "$1" ]]
}

open_issue_for() {
  gh issue list --label "$label" --state open --json number,title \
    --jq "map(select(.title | startswith(\"$1:\")))[0].number // empty"
}

run() {
  if [[ ${DRY_RUN:-} == 1 ]]; then
    printf '%q ' "$@"
    echo
  else
    "$@"
  fi
}

# Tools from the user's global config would otherwise show up locally.
tools=$(mise ls --current --json | jq -r --arg dir "$PWD/" '
  to_entries[]
  | select(.value[0].source.path | startswith($dir))
  | "\(.key) \(.value[0].requested_version)"')

run gh label create "$label" --color FBCA04 --force \
  --description "A newer runtime or tool release is available"

while read -r tool pinned; do
  wanted=$(latest_in_line "$tool" "$pinned")
  newest=$(mise latest "$tool")
  issue=$(open_issue_for "$tool")
  echo "$tool: pinned $pinned, line $wanted, newest $newest"

  if ! is_newer "$wanted" "$pinned"; then
    if [[ -n $issue ]]; then
      run gh issue close "$issue" --comment "$tool $pinned is current."
    fi
    continue
  fi

  title="$tool: $pinned → $wanted"
  body="$tool $wanted is available; the project pins $pinned.

Newest $tool release overall: $newest.

Update the pin, then deploy to integration before production."

  if [[ -n $issue ]]; then
    run gh issue edit "$issue" --title "$title" --body "$body"
  else
    run gh issue create --label "$label" --title "$title" --body "$body"
  fi
done <<<"$tools"
