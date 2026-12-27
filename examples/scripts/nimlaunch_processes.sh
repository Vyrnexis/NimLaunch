#!/usr/bin/env bash
# NimLaunch example: end a program that hangs or uses too much memory.
#
# Lists your own processes, largest first, with their memory use. After you pick
# one it asks: "End" lets the program close properly, "Force quit" does not.
#
# Dependencies: nimlaunch, ps, awk, sort. Optional: notify-send.
#
# Bind it in nimlaunch.toml:
#   [[shortcuts]]
#   group    = "scripts"
#   label    = "End a program"
#   base     = "bash ~/.config/nimlaunch/scripts/nimlaunch_processes.sh"
#   mode     = "shell"
#   run_mode = "spawn"
set -euo pipefail

NIMLAUNCH_BIN="${NIMLAUNCH_BIN:-nimlaunch}"
PS_BIN="${PS_BIN:-ps}"

# Stops with status $1 and a message. Started from NimLaunch there is no terminal
# to read it in, so it is shown as a notification too.
fail() {
  printf 'nimlaunch_processes: %s\n' "$2" >&2
  if command -v notify-send >/dev/null 2>&1; then
    notify-send "NimLaunch" "$2" -i dialog-error || true
  fi
  exit "$1"
}

# Exits with an actionable message when a required command is unavailable.
require_command() {
  local command_name="$1"

  if ! command -v "$command_name" >/dev/null 2>&1; then
    fail 127 "required command not found: $command_name"
  fi
}

# Prints one dmenu row: a label plus an icon name or path.
item() {
  printf '%s\0icon\x1f%s\n' "$1" "${2:-}"
}

# Exits quietly when the menu was cancelled (status 1), otherwise propagates.
cancelled() {
  (($1 == 1)) && exit 0
  exit "$1"
}

# Prints the index of the first argument within the remaining ones.
index_of() {
  local needle="$1" index=0 candidate
  shift
  for candidate in "$@"; do
    if [[ "$candidate" == "$needle" ]]; then
      printf '%s' "$index"
      return 0
    fi
    index=$((index + 1))
  done
  return 1
}

# Sends a desktop notification when notify-send is available.
notify() {
  if command -v notify-send >/dev/null 2>&1; then
    notify-send "Processes" "$1" -i utilities-system-monitor || true
  fi
}

# Prints the start time and name of process $1, which together identify it: a
# process ID alone may be given to another program once the first one ends.
identity() {
  LC_ALL=C "$PS_BIN" -o lstart=,comm= -p "$1" 2>/dev/null || true
}

require_command "$NIMLAUNCH_BIN"
require_command "$PS_BIN"
require_command awk

declare -a pids=() names=() labels=() identities=()
while IFS=$'\t' read -r pid memory name identity; do
  pids+=("$pid")
  names+=("$name")
  identities+=("$identity")
  labels+=("$name — $memory MB ($pid)")
done < <(
  # Skips this script and everything it started, and entries without memory.
  # lstart is five words; the name after it may contain spaces.
  LC_ALL=C "$PS_BIN" -u "$(id -u)" -o pid=,ppid=,rss=,lstart=,comm= | sort -k3,3nr |
    awk -v self="$$" '
      $1 == self || $2 == self || $3 == 0 { next }
      {
        pid = $1; memory = $3 / 1024
        sub(/^ *[0-9]+ +[0-9]+ +[0-9]+ /, "")
        identity = $0
        sub(/^([^ ]+ +){5}/, "")
        printf "%s\t%.0f\t%s\t%s\n", pid, memory, $0, identity
      }'
)
((${#pids[@]} > 0)) || fail 1 "no processes found"

selection="$(
  for index in "${!labels[@]}"; do
    item "${labels[$index]}" "${names[$index],,}"
  done | "$NIMLAUNCH_BIN" --dmenu -p "End:"
)" || cancelled $?
[[ -n "$selection" ]] || exit 0

index="$(index_of "$selection" "${labels[@]}")" || fail 1 "no such process: $selection"
pid="${pids[$index]}"
name="${names[$index]}"
before="${identities[$index]}" # from the list, not from after the choice

answer="$({
  item "Cancel" dialog-cancel
  item "End $name" process-stop
  item "Force quit $name (unsaved work is lost)" edit-bomb
} | "$NIMLAUNCH_BIN" --dmenu -p "$name:")" || cancelled $?

case "$answer" in
  "End $name") signal=TERM ;;
  "Force quit $name"*) signal=KILL ;;
  *) exit 0 ;;
esac

if [[ -z "$before" || "$(identity "$pid")" != "$before" ]]; then
  notify "$name has already ended"
  exit 0
fi
kill -s "$signal" "$pid" 2>/dev/null || fail 1 "could not end $name"
for _ in {1..20}; do
  if [[ "$(identity "$pid")" != "$before" ]]; then
    notify "$name has ended"
    exit 0
  fi
  sleep 0.1
done
notify "$name is still running. Try Force quit."
