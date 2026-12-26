#!/usr/bin/env bash
# The SUPER+A sessions, for AiPrompt.qml: history, starting and reopening them, and a commit for every change.
#   ai-session.sh list            JSON [{p: opening prompt, id, cwd, ai: from SUPER+A, start, end, secs, turns: last few {q, a},
#                                       files edited, commits made meanwhile, live: still running}], oldest first
#   ai-session.sh commits         number of commits in the repository
#   ai-session.sh dirty           uncommitted files of the config's repository
#   ai-session.sh clean commit|stash
#   ai-session.sh new PROMPT      hypr-ai, with the commit rule added (ai-bin/claude)
#   ai-session.sh resume ID CWD AI [PROMPT]   open that session in a terminal, sending it PROMPT
#   ai-session.sh stop HYPR_AI    Stop hook: hypr-ai's check, then make Claude commit
set -u
DIR="${HYPR_DIR:-$HOME/.config/hypr}"
LOG="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-ai/hypr-ai.log"
SELF="$(readlink -f "$0")"
BIN="$(dirname "$SELF")/ai-bin"
HYPR_AI="$(readlink -f "$DIR")/../scripts/hypr-ai"
[ -x "$HYPR_AI" ] || HYPR_AI="$(command -v hypr-ai)"

repo() { git -C "$(readlink -f "$DIR")" "$@"; }
dirty() { repo status --porcelain 2>/dev/null; }

case "${1:-}" in
list)
  # every session in a hypr project (not the throwaway demo in /tmp); ai: hypr-ai logged its opening prompt
  # sessions Claude Code is running right now (a file per process, left behind after a crash)
  live=$(for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/sessions/*.json; do
    pid=${f##*/}; [ -d "/proc/${pid%.json}" ] && jq -r .sessionId "$f"
  done 2>/dev/null)
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*hypr*/*.jsonl; do
    [ -f "$f" ] && jq -cn '
      def text: .message.content | if type == "string" then . else [.[]? | select(.type == "text") | .text] | join(" ") end;
      reduce inputs as $l ({};
        if $l.timestamp then # secs: time at work, a gap counts for at most 5 minutes (a session left open is not work)
          ($l.timestamp[0:19] + "Z" | fromdate) as $now
          | .secs += (if .last then [[$now - .last, 0] | max, 300] | min else 0 end) | .last = $now | .end = $l.timestamp
        else . end
        | if $l.type == "user" and $l.isMeta != true then
            ($l | text) as $p
            | if $p != "" and ($p | startswith("<") | not) and ($p | startswith("[Request interrupted") | not)
              then (if .p == null then . + {p: $p, id: $l.sessionId, cwd: $l.cwd, start: $l.timestamp} else . end)
                | .turns = (.turns + [{q: ($p[0:300] | gsub("\\s+"; " ")), a: ""}])[-3:]
              else . end
          elif $l.type == "assistant" then
            ($l | text) as $r
            | (if $r != "" and .turns then .turns[-1].a = ($r[0:600] | gsub("\\n\\s*\n"; "\n")) else . end)
            | reduce ($l.message.content[]? | select(.type == "tool_use" and (.name == "Edit" or .name == "Write"))
                | .input.file_path | select(type == "string" and (startswith("/tmp/") | not))) as $f (.; .files[$f | split("/") | last] = true)
          else . end)
      | select(.p != null and (.cwd | startswith("/tmp/") | not))' "$f" 2>/dev/null
  done | jq -cs --arg live "$live" --rawfile log <(cat "$LOG" 2>/dev/null) --rawfile git <(repo log --format='%ct%x09%s' 2>/dev/null) '
    ($log | split("\n") | map(capture("^\\[[0-9]{4}-[^]]*\\] (?<p>.+)$").p) | INDEX(.)) as $sent
    | ($git | split("\n") | map(split("\t") | select(length > 1) | {t: (.[0] | tonumber), s: .[1]})) as $commits
    | def secs: .[0:19] + "Z" | fromdate;
    sort_by(.start) | map((.start | secs) as $a | (.end | secs) as $b | . + {files: (.files // {} | keys),
        live: (.id as $id | $live | split("\n") | index($id) != null),
        commits: [$commits[] | select(.t >= $a and .t <= $b + 120) | .s],p: (.p | gsub("\n"; " ")), ai: ($sent[.p | split("\n")[0]] != null)})'
  ;;
commits)
  repo rev-list --count HEAD 2>/dev/null
  ;;
dirty)
  dirty
  ;;
clean)
  case "${2:-}" in
  commit) repo add -A && repo commit -qm "Uncommitted changes from before a hypr-ai session" ;;
  stash) repo stash push -q -u -m "before a hypr-ai session" ;;
  *) false ;;
  esac || { notify-send -u critical "Hypr AI" "could not ${2:-clean} the uncommitted changes, nothing started"; exit 1; }
  ;;
new)
  PATH="$BIN:$PATH" exec "$HYPR_AI" "$2"
  ;;
stop)
  payload=$(cat)
  out=$(printf '%s' "$payload" | "$2" --hook stop)
  # anything printed means the change failed and was rolled back
  if [ -n "$out" ]; then printf '%s\n' "$out"; exit 0; fi
  [ -n "$(dirty)" ] || exit 0
  if [ "$(printf '%s' "$payload" | jq -r '.stop_hook_active // false')" != true ]; then
    jq -n '{decision: "block", reason: "hypr-apply succeeded and there are uncommitted changes. Commit them now with git add and git commit, with a short message that says what changed."}'
  else # asked once already: commit it ourselves, so no change is left behind
    repo add -A && repo commit -qm "hypr-ai: changes left uncommitted by the session" ||
      notify-send -u critical "Hypr AI" "the change could not be committed"
  fi
  ;;
resume)
  term="${TERMINAL:-kitty}"
  case "$(basename "$term")" in
  kitty) t="$term --class=dev.hypr.ai --title=hypr-ai" ;;
  foot) t="$term --app-id=dev.hypr.ai --title=hypr-ai" ;;
  *) t="$term --class=dev.hypr.ai --title=hypr-ai -e" ;;
  esac
  # shellcheck disable=SC2086
  exec ${HYPR_AI_TERM:-$t} bash "$SELF" run "$2" "$3" "${4:-true}" "${5:-}"
  ;;
run)
  cd "$3" || exit 1
  # a session started by hand resumes as it was, without hypr-ai's limits and hooks
  [ "${4:-true}" = true ] || exec claude --resume "$2" ${5:+"$5"}
  HYPR_AI_MODEL="${HYPR_AI_MODEL:-sonnet}"
  # shellcheck source=/dev/null
  [ -f "$DIR/hypr-ai.conf" ] && . "$DIR/hypr-ai.conf"
  # the same checks as a new session: hypr-ai's hooks validate and roll back after every turn
  settings=$(jq -nc --arg self "$HYPR_AI" '{
    sandbox: {enabled: false},
    hooks: {
      UserPromptSubmit: [{hooks: [{type: "command", command: ($self + " --hook prompt")}]}],
      Stop: [{hooks: [{type: "command", command: ($self + " --hook stop")}]}]
    }}')
  PATH="$BIN:$PATH" exec claude --resume "$2" ${5:+"$5"} --model "$HYPR_AI_MODEL" --permission-mode acceptEdits --settings "$settings" \
    --append-system-prompt "You edit the user's Hyprland setup in $DIR. Only modify files in $DIR. After every edit run: hypr-apply ." \
    --allowedTools Read Edit Write Glob Grep WebFetch "Bash(hypr-apply:*)" "Bash(hypr-progress:*)" "Bash(hyprctl:*)" "Bash(Hyprland --verify-config:*)"
  ;;
esac
