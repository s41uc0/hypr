#!/usr/bin/env bash
# The SUPER+A sessions, for AiPrompt.qml: history, starting and reopening them, and a commit for every change.
#   ai-session.sh list            JSON [{p: opening prompt, id, cwd, ai: from SUPER+A, start, end, secs, turns: last few {q, a},
#                                       files edited, commits {h, s, reverted} the session made, live: still running}], oldest first
#   ai-session.sh commits         number of commits in the repository
#   ai-session.sh dirty           uncommitted files of the config's repository
#   ai-session.sh clean commit|stash
#   ai-session.sh new PROMPT      hypr-ai, with the commit rule added (ai-bin/claude)
#   ai-session.sh resume ID CWD AI [PROMPT]   open that session in a terminal, sending it PROMPT
#   ai-session.sh prompt HYPR_AI  UserPromptSubmit hook: note where HEAD is, then hypr-ai's
#   ai-session.sh stop HYPR_AI    Stop hook: hypr-ai's check, make Claude commit, record the session's commits
#   ai-session.sh revert HASH     undo one of those commits (rolled back when the config then fails)
set -u
DIR="${HYPR_DIR:-$HOME/.config/hypr}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-ai"
LOG="$STATE/hypr-ai.log"
MADE="$STATE/commits" # "session hash" per commit a SUPER+A session made
SELF="$(readlink -f "$0")"
BIN="$(dirname "$SELF")/ai-bin"
HYPR_AI="$(readlink -f "$DIR")/../scripts/hypr-ai"
[ -x "$HYPR_AI" ] || HYPR_AI="$(command -v hypr-ai)"

repo() { git -C "$(readlink -f "$DIR")" "$@"; }
dirty() { repo status --porcelain 2>/dev/null; }
record() { # the commits since this turn's prompt
  local head="$STATE/head-$1"
  [ -f "$head" ] || return 0
  repo rev-list --reverse "$(cat "$head")..HEAD" 2>/dev/null | sed "s/^/$1 /" >> "$MADE"
  rm -f "$head"
}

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
  done | jq -cs --arg live "$live" --rawfile log <(cat "$LOG" 2>/dev/null) --rawfile git <(repo log --format='%H%x1f%s%x1f%b%x1e' 2>/dev/null) --rawfile made <(cat "$MADE" 2>/dev/null) '
    ($log | split("\n") | map(capture("^\\[[0-9]{4}-[^]]*\\] (?<p>.+)$").p) | INDEX(.)) as $sent
    | ($git | split("\u001e") | map(ltrimstr("\n") | split("\u001f") | select(length > 2))) as $all
    | ($all | map({key: .[0], value: .[1]}) | from_entries) as $subject
    | ($all | map(.[2] | capture("This reverts commit (?<h>[0-9a-f]{40})").h) | INDEX(.)) as $reverted
    | ($made | split("\n") | map(split(" ") | select(length == 2))) as $commits
    | sort_by(.start) | map(.id as $id | . + {files: (.files // {} | keys),
        live: ($live | split("\n") | index($id) != null),
        commits: [$commits[] | select(.[0] == $id and $subject[.[1]] != null) | .[1] | {h: ., s: $subject[.], reverted: ($reverted[.] != null)}],p: (.p | gsub("\n"; " ")), ai: ($sent[.p | split("\n")[0]] != null)})'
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
prompt)
  payload=$(cat)
  mkdir -p "$STATE"
  repo rev-parse HEAD > "$STATE/head-$(printf '%s' "$payload" | jq -r .session_id)" 2>/dev/null
  printf '%s' "$payload" | "$2" --hook prompt
  ;;
stop)
  payload=$(cat)
  id=$(printf '%s' "$payload" | jq -r .session_id)
  out=$(printf '%s' "$payload" | "$2" --hook stop)
  # anything printed means the change failed and was rolled back
  if [ -n "$out" ]; then record "$id"; printf '%s\n' "$out"; exit 0; fi
  [ -n "$(dirty)" ] || { record "$id"; exit 0; }
  if [ "$(printf '%s' "$payload" | jq -r '.stop_hook_active // false')" != true ]; then
    jq -n '{decision: "block", reason: "hypr-apply succeeded and there are uncommitted changes. Commit them now with git add and git commit, with a short message that says what changed."}'
  else # asked once already: commit it ourselves, so no change is left behind
    repo add -A && repo commit -qm "hypr-ai: changes left uncommitted by the session" ||
      notify-send -u critical "Hypr AI" "the change could not be committed"
    record "$id"
  fi
  ;;
revert)
  subject=$(repo log -1 --format=%s "$2")
  fail() { notify-send -u critical "Hypr AI: not reverted" "$subject: $1"; exit 1; }
  [ -z "$(dirty)" ] || fail "there are uncommitted changes"
  repo revert --no-edit "$2" >/dev/null 2>&1 || { repo revert --abort 2>/dev/null; fail "later changes build on it, ask Claude to remove it"; }
  if ! hypr-apply >/dev/null 2>&1; then
    repo reset -q --hard HEAD~1 # the tree was clean: this only drops the revert
    hypr-apply >/dev/null 2>&1
    fail "the config does not load without it"
  fi
  notify-send "Hypr AI" "reverted: $subject"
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
