#!/usr/bin/env bash
# NimLaunch example: interactive calculator.
#
# Type an expression and press Enter: the answer appears as the first row, above
# your earlier calculations. Press Enter again to copy it to the clipboard and
# quit, or pick an earlier row to copy that one. Esc quits without copying.
#
# Supported: + - * / % ^ and parentheses, sqrt() sin() cos() atan() ln() exp(),
# and pi. Anything else is rejected.
#
# Dependencies: nimlaunch, awk. Optional: wl-copy or xclip (clipboard; the
#               result is printed without them), notify-send.
# Start with an expression: nimlaunch_calculator.sh "2 * (3 + 4)"
#
# Bind it in nimlaunch.toml:
#   [[shortcuts]]
#   group    = "scripts"
#   label    = "Calculator"
#   base     = "bash ~/.config/nimlaunch/scripts/nimlaunch_calculator.sh"
#   mode     = "shell"
#   run_mode = "spawn"
set -euo pipefail

NIMLAUNCH_BIN="${NIMLAUNCH_BIN:-nimlaunch}"
AWK_BIN="${AWK_BIN:-awk}"
WL_COPY_BIN="${WL_COPY_BIN:-wl-copy}"
XCLIP_BIN="${XCLIP_BIN:-xclip}"
HINT="Type an expression, then press Enter"

# Stops with status $1 and a message. Started from NimLaunch there is no terminal
# to read it in, so it is shown as a notification too.
fail() {
  printf 'nimlaunch_calculator: %s\n' "$2" >&2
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

# Sends a desktop notification when notify-send is available.
notify() {
  if command -v notify-send >/dev/null 2>&1; then
    notify-send "Calculator" "$1" -i accessories-calculator || true
  fi
}

# Evaluates expression $1. On success sets `result` and returns 0; otherwise
# sets `error` and returns 1.
evaluate() {
  local expression="${1,,}" checked output
  local allowed='^[-+*/%^()._[:space:][:digit:]]+$'
  local number='[0-9.]' space='[[:space:]]'

  expression="${expression//×/*}"
  expression="${expression//÷//}"
  expression="${expression//"ln("/"log("}"
  expression="${expression//pi/(3.141592653589793)}"

  # With the known functions blanked out only digits and operators may remain:
  # the text becomes part of an awk program.
  checked="$expression"
  for output in sqrt sin cos atan log exp; do
    checked="${checked//"$output("/_(}"
  done
  if [[ -z "${expression//[[:space:]]/}" ]]; then
    error="Empty expression"
    return 1
  fi
  if [[ "$expression" == *_* || ! "$checked" =~ $allowed ]]; then
    error="Unsupported characters in: $1"
    return 1
  fi
  # awk would join "2 (3)" to 23 and read a leading "/" as a pattern.
  if [[ "$checked" =~ $number$space*[_\(] || "$checked" =~ \)$space*[0-9._\(] ||
    "$checked" =~ $number$space+$number ]]; then
    error="Use * to multiply: $1"
    return 1
  fi
  if [[ "$checked" =~ (^|[-+*/%^\(])$space*[/] || "$checked" =~ [.][0-9]*[.] ||
    "$checked" =~ [+][+]|-- ]]; then
    error="Invalid expression: $1"
    return 1
  fi

  # Whole numbers print in full; anything else is rounded to 12 digits.
  output="$(LC_ALL=C "$AWK_BIN" "
    function atan(x) { return atan2(x, 1) }
    BEGIN {
      value = $expression
      whole = value == int(value) && value < 1e15 && value > -1e15
      printf whole ? \"%.0f\" : \"%.12g\", value
    }" 2>/dev/null)" || output=""
  if [[ ! "$output" =~ ^-?[0-9]+([.][0-9]+)?(e[-+][0-9]+)?$ ]]; then
    error="Invalid expression: $1"
    return 1
  fi
  [[ "$output" != "-0" ]] || output=0
  result="$output"
}

# Copies $1 with wl-copy (Wayland) or xclip (X11), else prints it.
copy_result() {
  if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v "$WL_COPY_BIN" >/dev/null 2>&1; then
    printf '%s' "$1" | "$WL_COPY_BIN"
    notify "Copied $1 to the clipboard"
  elif command -v "$XCLIP_BIN" >/dev/null 2>&1; then
    printf '%s' "$1" | "$XCLIP_BIN" -selection clipboard
    notify "Copied $1 to the clipboard"
  else
    printf '%s\n' "$1"
    notify "Result: $1 (no clipboard tool found)"
  fi
}

require_command "$NIMLAUNCH_BIN"
require_command "$AWK_BIN"

# History, newest first: expression and result are kept in parallel arrays.
declare -a history_expressions=() history_results=()
result="" error="" previous_error=""

# Records a successful calculation, replacing an identical older entry.
remember() {
  local -a expressions=("$1") results=("$2")
  local index

  for index in "${!history_expressions[@]}"; do
    [[ "${history_expressions[$index]}" == "$1" ]] && continue
    expressions+=("${history_expressions[$index]}")
    results+=("${history_results[$index]}")
  done
  history_expressions=("${expressions[@]}")
  history_results=("${results[@]}")
}

if [[ -n "$*" ]]; then
  if evaluate "$*"; then
    remember "$*" "$result"
  fi
fi

while true; do
  selection="$({
    [[ -z "$error" ]] || item "$error" dialog-error
    ((${#history_results[@]} == 0)) || item "= ${history_results[0]}" edit-copy
    for index in "${!history_expressions[@]}"; do
      item "${history_expressions[$index]} = ${history_results[$index]}" accessories-calculator
    done
    item "$HINT" dialog-information
  } | "$NIMLAUNCH_BIN" --dmenu --input -p "Calc:")" || cancelled $?

  previous_error="$error"
  error=""
  # A row from the list copies its result; anything else is a new expression.
  if ((${#history_results[@]} > 0)) && [[ "$selection" == "= ${history_results[0]}" ]]; then
    copy_result "${history_results[0]}"
    exit 0
  fi
  for index in "${!history_expressions[@]}"; do
    if [[ "$selection" == "${history_expressions[$index]} = ${history_results[$index]}" ]]; then
      copy_result "${history_results[$index]}"
      exit 0
    fi
  done
  [[ -n "$selection" && "$selection" != "$HINT" && "$selection" != "$previous_error" ]] || continue

  if evaluate "$selection"; then
    remember "$selection" "$result"
  fi
done
