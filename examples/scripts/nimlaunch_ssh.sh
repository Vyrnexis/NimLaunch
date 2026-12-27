#!/usr/bin/env bash
# NimLaunch example: connect to an SSH host in a terminal.
#
# Lists the hosts from ~/.ssh/config and the files it includes, without wildcard
# patterns. Pick one, or type any other destination such as user@server and
# press Enter; if a listed host matches what you typed, press Shift+Enter.
# Given a destination, it connects at once: nimlaunch_ssh.sh server -p 2222
#
# Dependencies: nimlaunch, ssh, awk and a terminal emulator. Optional:
#               notify-send.
# Overrides:    NIMLAUNCH_TERMINAL="kitty" chooses the terminal; otherwise
#               $TERMINAL and then a list of common ones are tried.
#
# Bind it in nimlaunch.toml:
#   [[shortcuts]]
#   group    = "scripts"
#   label    = "SSH"
#   base     = "bash ~/.config/nimlaunch/scripts/nimlaunch_ssh.sh"
#   mode     = "shell"
#   run_mode = "spawn"
set -euo pipefail

NIMLAUNCH_BIN="${NIMLAUNCH_BIN:-nimlaunch}"
SSH_BIN="${SSH_BIN:-ssh}"
SSH_CONFIG="${SSH_CONFIG:-$HOME/.ssh/config}"

# Stops with status $1 and a message. Started from NimLaunch there is no terminal
# to read it in, so it is shown as a notification too.
fail() {
  printf 'nimlaunch_ssh: %s\n' "$2" >&2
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

# Prints the host names of config file $1, then those of its Include files.
# Include paths are relative to ~/.ssh and may hold wildcards. $2 is the depth,
# which stops files that include each other.
list_hosts() {
  local keyword value file
  [[ -r "$1" ]] && (($2 < 8)) || return 0

  while read -r keyword value; do
    if [[ "$keyword" == host ]]; then
      printf '%s\n' "$value"
      continue
    fi
    value="${value/#\~\//$HOME/}"
    [[ "$value" == /* ]] || value="$HOME/.ssh/$value"
    while IFS= read -r file; do
      list_hosts "$file" "$(($2 + 1))"
    done < <(compgen -G "$value" || true)
  done < <(awk '
    { sub(/^[ \t]+/, ""); sub(/[ \t]*=[ \t]*/, " ") }
    tolower($1) == "host" || tolower($1) == "include" {
      for (i = 2; i <= NF; i++) {
        if ($i ~ /^#/) break
        gsub(/"/, "", $i)
        if (tolower($1) == "include" || $i !~ /[*?!]/) print tolower($1), $i
      }
    }' "$1")
}

# Replaces this script with a terminal that runs the given command.
open_terminal() {
  local candidate
  local -a terminal=()

  for candidate in "${NIMLAUNCH_TERMINAL:-}" "${TERMINAL:-}" kitty alacritty wezterm foot \
    gnome-terminal konsole xfce4-terminal xterm; do
    read -ra terminal <<<"$candidate"
    ((${#terminal[@]} > 0)) || continue
    command -v "${terminal[0]}" >/dev/null 2>&1 || continue
    case "${terminal[0]##*/}" in
      kitty | foot) exec "${terminal[@]}" "$@" ;;
      wezterm) exec "${terminal[@]}" start -- "$@" ;;
      gnome-terminal) exec "${terminal[@]}" -- "$@" ;;
      xfce4-terminal) exec "${terminal[@]}" -x "$@" ;;
      *) exec "${terminal[@]}" -e "$@" ;;
    esac
  done
  fail 127 "no terminal found; set NIMLAUNCH_TERMINAL"
}

require_command "$NIMLAUNCH_BIN"
require_command "$SSH_BIN"
require_command awk

# With arguments, connect at once: `:ssh server -p 2222`.
host="$*"
if [[ -z "$host" ]]; then
  hosts="$(list_hosts "$SSH_CONFIG" 0 | awk '!seen[$0]++')"

  host="$({
    while IFS= read -r name; do
      [[ -z "$name" ]] || item "$name" network-server
    done <<<"$hosts"
  } | "$NIMLAUNCH_BIN" --dmenu -p "SSH:")" || cancelled $?
  [[ -n "$host" ]] || exit 0
fi

# Typed text is split like on a command line, so "server -p 2222" works; "--"
# is not possible then, so a leading dash is refused.
read -ra destination <<<"$host"
((${#destination[@]} > 0)) || exit 0
[[ "${destination[0]}" != -* ]] || fail 2 "not a host: $host"
open_terminal "$SSH_BIN" "${destination[@]}"
