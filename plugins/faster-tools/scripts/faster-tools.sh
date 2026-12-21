#!/bin/sh
# faster-tools: notices when the agent keeps re-running a slow shell command, and nudges it to speed
# that command up. Called by the hooks in ../hooks/hooks.json with the hook event name as $1 and the
# hook's JSON on stdin. Needs jq (built into macOS 15+, one package away elsewhere). Silent on errors:
# a timing helper must never get in the way of the work it's timing.

event=$1
threshold=${FASTER_TOOLS_THRESHOLD:-60} # seconds; anything quicker is never recorded

if ! command -v jq >/dev/null 2>&1; then
  [ "$event" = SessionStart ] && printf '%s\n' '{"systemMessage":"faster-tools is inactive: it needs jq, which wasn’t found on this machine."}'
  exit 0
fi

input=$(cat)
field() { printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null; }

session=$(field .session_id | tr -cd 'A-Za-z0-9_-')
[ -n "$session" ] || exit 0
root=${CLAUDE_PLUGIN_DATA:-${TMPDIR:-/tmp}/faster-tools}/sessions
dir=$root/$session
now=$(date +%s)

# A short, stable name for a command, so re-runs of the same thing match even when their pipes,
# redirects, env vars and flags differ: "cd x && FOO=1 node a/b.mjs --fast 2>&1 | grep y" -> "node b.mjs".
signature() {
  jq -rn --arg c "$1" '
    def basename: sub("^.*/"; "");
    ($c | split("\n") | map(select(test("^\\s*(#.*)?$") | not)) | .[0] // "")
    | [splits("\\s*(&&|\\|\\||;)\\s*")]
    | map(select(test("^\\s*((cd|export|source|set|pushd|popd|\\.)(\\s|$))|^\\s*$") | not))
    | (.[0] // "") | (split("|")[0] // "")
    | [splits("\\s+")] | map(select(length > 0))
    | reduce .[] as $t ({out: [], skip: false};
        if .skip then .skip = false
        elif ($t | test("^[0-9&]*(>>?|<<?)$")) then .skip = true
        elif ($t | test("[<>]")) then .
        else .out += [$t] end)
    | .out
    | until(length == 0 or (.[0] | test("^[A-Za-z_][A-Za-z0-9_]*=|^(time|/usr/bin/time|timeout|gtimeout|nice|nohup|env|command|exec|sudo)$|^-|^[0-9.]+[smh]?$") | not); .[1:])
    | if length == 0 then "" else
        map(gsub("[\"\u0027]"; ""))
        | [(.[0] | basename)] + ([.[1:][] | select(test("^-") | not) | basename] | .[:1])
        | join(" ")
      end' 2>/dev/null
}

human() { # 95 -> 95s, 190 -> 3m 10s
  if [ "$1" -lt 60 ]; then printf '%ss' "$1"; else printf '%sm %ss' $(($1 / 60)) $(($1 % 60)); fi
}

ordinal() {
  case $1 in
    *1[123]) printf '%sth' "$1" ;;
    *1) printf '%sst' "$1" ;;
    *2) printf '%snd' "$1" ;;
    *3) printf '%srd' "$1" ;;
    *) printf '%sth' "$1" ;;
  esac
}

# Records one slow run and prints a nudge when it's a repeat: on the 2nd slow run of a command, then
# the 4th, 8th and so on, so a command that's necessarily slow doesn't nag every time.
record() { # signature, seconds, where-it-ran
  [ -n "$1" ] && [ "$2" -ge "$threshold" ] || return 0
  mkdir -p "$dir" && printf '%s\t%s\n' "$1" "$2" >> "$dir/slow.tsv"
  set -- "$1" "$2" "$3" $(awk -F'\t' -v s="$1" '$1 == s { n++; t += $2 } END { print n + 0, t + 0 }' "$dir/slow.tsv")
  n=$4 total=$5
  case $n in 2 | 4 | 8 | 16 | 32 | 64) ;; *) return 0 ;; esac
  printf '⏱ faster-tools: `%s` just took %s%s. That’s its %s slow run this session (%s in total). If you’ll run it again, make it faster first: run independent parts in parallel, wait for a specific condition instead of sleeping a fixed time, use timeouts sized to what you’re actually waiting for, or narrow what it covers. If it’s necessarily this slow, say so in a line and carry on; adding the comment `# slow-ok` to the command stops these notes for it.' \
    "$1" "$(human "$2")" "$3" "$(ordinal "$n")" "$(human "$total")"
}

say() { # event, message
  [ -n "$2" ] && jq -cn --arg e "$1" --arg m "$2" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $m}}'
}

# Background commands report their start here and their end later, through the task notification
# (or, failing that, their output file's final "[exited with code N]" line).
finish_task() { # task id, end time
  f=$dir/bg/$1
  [ -f "$f" ] || return 0
  IFS='	' read -r start sig _ < "$f"
  rm -f "$f"
  record "$sig" $(($2 - start)) ' in the background'
}

case $event in
  SessionStart)
    # Forget sessions nobody has touched for two days.
    [ -d "$root" ] && find "$root" -mindepth 1 -maxdepth 1 -type d -mtime +2 -exec rm -rf {} + 2>/dev/null
    printf '%s\n' "The faster-tools plugin is on: when a command you’ll run again is slow (${threshold}s or more), speed it up before re-running it, and it will remind you when it sees a slow command repeat. Add the comment \`# slow-ok\` to a command that’s known to be slow so it’s left alone."
    ;;

  PostToolUse | PostToolUseFailure)
    [ "$(field .tool_name)" = Bash ] || exit 0
    cmd=$(field .tool_input.command)
    case $cmd in *slow-ok*) exit 0 ;; esac
    ms=$(field .duration_ms)
    case $ms in '' | *[!0-9]*) exit 0 ;; esac
    task=$(field .tool_response.backgroundTaskId | tr -cd 'A-Za-z0-9_-')
    sig=$(signature "$cmd")
    if [ -n "$task" ]; then
      # Started in the background, or moved there partway through: it began $ms ago.
      mkdir -p "$dir/bg" && printf '%s\t%s\t%s\n' $((now - ms / 1000)) "$sig" "$(field .tool_response.backgroundOutputPath)" > "$dir/bg/$task"
    else
      say "$event" "$(record "$sig" $((ms / 1000)) '')"
    fi
    ;;

  UserPromptSubmit)
    # A finished background command arrives as a <task-notification> prompt.
    prompt=$(field .prompt)
    case $prompt in *'<task-notification>'*) ;; *) exit 0 ;; esac
    task=$(printf '%s' "$prompt" | sed -n 's:.*<task-id>\([A-Za-z0-9_-]*\)</task-id>.*:\1:p' | head -1)
    [ -n "$task" ] && say "$event" "$(finish_task "$task" "$now")"
    ;;

  PostToolBatch)
    # Fallback for background commands whose notification hasn't come through yet.
    [ -d "$dir/bg" ] || exit 0
    notes=
    for f in "$dir"/bg/*; do
      [ -f "$f" ] || continue
      IFS='	' read -r _ _ out < "$f"
      [ -n "$out" ] && [ -f "$out" ] && tail -n 1 "$out" 2>/dev/null | grep -q '^\[exited with code' || continue
      # When the output file was last written is when the command finished (GNU stat, then BSD/macOS).
      ended=$(stat -c %Y "$out" 2>/dev/null || stat -f %m "$out" 2>/dev/null)
      case $ended in '' | *[!0-9]*) ended=$now ;; esac
      note=$(finish_task "${f##*/}" "$ended")
      [ -n "$note" ] && notes="$notes${notes:+

}$note"
    done
    say "$event" "$notes"
    ;;

  SessionEnd)
    rm -rf "$dir"
    ;;
esac
exit 0
