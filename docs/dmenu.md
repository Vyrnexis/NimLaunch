# Dmenu mode

`nimlaunch --dmenu` turns NimLaunch into a generic picker. It does not scan
applications: it reads rows from standard input, shows them in the usual window
and theme, and prints the chosen row on standard output. That makes it the
building block for audio, Wi-Fi, power, clipboard and window menus; the
[example scripts](../examples/README.md) are all built on it.

```bash
printf 'one\ntwo\nthree\n' | nimlaunch --dmenu
```

- [Usage](#usage)
- [Input format](#input-format)
- [Output and exit codes](#output-and-exit-codes)
- [Free text](#free-text) and [passwords](#passwords)
- [Matching](#matching)
- [Writing your own script](#writing-your-own-script)
- [Adding scripts to NimLaunch](#adding-scripts-to-nimlaunch)

## Usage

```
nimlaunch --dmenu [-p PROMPT] [--index | --input] [-i] [--dry-run] [-c CONFIG]
nimlaunch --dmenu --password [-p PROMPT] [-c CONFIG]
```

| Option | Meaning |
|--------|---------|
| `--dmenu` | Read rows from stdin and print the selection |
| `-p`, `--prompt TEXT` | Replace the configured `[input] prompt` for this run; only valid with `--dmenu` |
| `-c`, `--config PATH` | Use another config file (theme, font, width, icons) |
| `--index` | Print the 0-based index of the chosen input line instead of its text |
| `--input` | [Free text](#free-text) first: what you type becomes the first row, so `Enter` returns it. Not allowed with `--index` or `--password` |
| `--password` | Hidden free text: typed characters show as `•`. Not allowed without `--dmenu` or with `--index` |
| `-i` | Accepted for dmenu/rofi compatibility; matching is always case-insensitive |
| `--dry-run` | Accepted, but has no effect: dmenu mode only prints anyway |

Dmenu mode uses your normal configuration, so it follows your theme, font and
window settings. It skips the launcher's single-instance toggle: a dmenu run
neither closes nor is closed by the regular launcher.

## Input format

One row per line. Empty lines are ignored, a trailing carriage return is
stripped, and duplicate rows stay separate, in their original order.

### Icons

Add an icon with rofi's row option syntax: the label, a NUL byte, then
`icon` and the unit separator `\x1f` followed by an icon name or path.

```bash
printf 'Firefox\0icon\x1ffirefox\nNotes\0icon\x1f/home/me/notes.svg\n' | nimlaunch --dmenu
```

- A **name** is looked up in your icon theme, like desktop-entry icons.
- A **path** is anything containing a `/` (use an absolute one) that points to a
  PNG, SVG or XPM file; the extension may be left off. JPEG is not supported.
- A row with an unknown icon is shown without one. `[icons] enabled = false`
  hides all icons.
- The label is always the text before the NUL.

### Row options

After the NUL come `key`, `value` pairs separated by the unit separator
`\x1f`, so several can be combined:

```bash
printf 'Firefox\0icon\x1ffirefox\x1fmeta\x1fweb browser\nSection\0nonselectable\x1ftrue\n' | nimlaunch --dmenu
```

| Key | Effect |
|-----|--------|
| `icon` | Icon name or path (see above) |
| `meta` | Extra search text. It is matched but never shown, and a row that only matches through `meta` ranks below label matches |
| `nonselectable` | With value `true` the row is a heading: it is shown, but the selection skips it |

Unknown keys are ignored.

Use `printf`, not `echo -e`, and never put a NUL in the label itself. Keep
labels to a single line: a newline would start a new row. Lines end at `\n` or
`\r\n`. Blank lines are not shown, but they keep their place in `--index`
numbering.

## Output and exit codes

| Result | stdout | Exit status |
|--------|--------|-------------|
| Row chosen with `Enter` | The label, once, followed by a newline (icon data is not printed) | `0` |
| Row chosen with `--index` | Its 0-based position among all input lines (blank ones count), and a newline | `0` |
| Free text accepted (see below) | The typed text and a newline | `0` |
| Free text accepted with `--index` | nothing (typed text has no input line) | `1` |
| `Esc`, or the window loses focus | nothing | `1` |
| Bad command line | nothing; an error goes to stderr | `1` |

So `choice="$(… | nimlaunch --dmenu)" || exit 0` is the idiom for "do nothing
when cancelled". An empty row list is allowed: the window shows "No matches"
and still accepts free text.

## Free text

A script often needs a value that is not in the list: a note, an
expression, a new name. Use `--input` for that. What you type is shown as the
first row, already selected, so a plain `Enter` returns it:

```bash
note="$(printf 'Type a note, then press Enter\0nonselectable\x1ftrue\n' |
  nimlaunch --dmenu --input -p "Note:")" || exit 0
[[ -n "$note" ]] || exit 0
printf '%s\n' "$note" >> ~/notes.txt
```

Other rows stay in the list below the typed text, for example earlier values to
pick again.

Without `--input`, `Enter` picks the highlighted row, and the typed text is
returned in two cases:

- **`Shift+Enter`** always returns the typed text, whatever the list shows.
- **`Enter` while the list says "No matches"** returns it too.

Nothing is returned for an empty query.

The output of free text looks exactly like a chosen row, so compare it with
your known labels before acting on it, and treat anything else as input. The
[calculator](../examples/scripts/nimlaunch_calculator.sh) uses this for
expressions. For secrets, use `--password` below.

### Passwords

`--password` is for secrets:

```bash
password="$(nimlaunch --dmenu --password -p "Password:" </dev/null)" || exit 0
```

- The input shows one `•` per character, and the list only says what to do.
- A plain `Enter` returns the typed text, spaces included (`Shift+Enter` does
  too). With nothing typed it does nothing.
- Rows are not used. Nothing is read from a terminal; piped input is read and
  ignored.
- With `vim_mode` the command bar is already open, so you can type right away.

## Matching

Matching is case-insensitive and tolerant, so users rarely type a full label.
From best to weakest, a query matches a row when it is:

1. the **whole label** or a **prefix** of it,
2. a **substring**, ranked higher at the start of a word,
3. the **initials** of its words: `vsc` finds "Visual Studio Code",
4. its **letters in order**: `tdsk` finds "Telegram Desktop",
5. a substring with **one typo** (a wrong, missing, extra or swapped letter, for
   queries of three or more characters): `fierfox` finds "Firefox".

Matched characters are highlighted. Better matches come first and ties keep
the input order; with an empty query every row is shown in input order, so
sort the list the way you want it to appear.

## Writing your own script

The pattern is always the same: build rows, run `nimlaunch --dmenu`, map the
answer back to something to act on.

```bash
#!/usr/bin/env bash
set -euo pipefail

NIMLAUNCH_BIN="${NIMLAUNCH_BIN:-nimlaunch}"

ids=(work home)
labels=("Work profile" "Home profile")

choice="$(
  for label in "${labels[@]}"; do
    printf '%s\0icon\x1f%s\n' "$label" "user-identity"
  done | "$NIMLAUNCH_BIN" --dmenu -p "Profile:"
)" || exit 0   # Esc: nothing to do

for index in "${!labels[@]}"; do
  if [[ "${labels[$index]}" == "$choice" ]]; then
    switch-profile "${ids[$index]}"
    exit 0
  fi
done
echo "unknown choice: $choice" >&2
exit 1
```

Habits worth copying from the examples:

- Map the chosen label back to an **id by position**; do not parse ids out of
  the label. Make labels unique first (append the id when two rows collide).
- Treat exit status `1` as cancel, and exit `0`. Let other failures through.
- Make binaries overridable (`NIMLAUNCH_BIN`) so you can test with a fake.
- Check dependencies up front and exit `127` with a message saying what to install.
- For a submenu or a "← Back" row, just call `nimlaunch --dmenu` again from a
  function; when it returns you are back in the parent.

[`nimlaunch_showcase.sh`](../examples/scripts/nimlaunch_showcase.sh) is written
as a tutorial and starts with copy-ready helpers: `have_command`, `item` (one
row with an icon), `menu`, `confirm` (yes/no) and `prompt_text` (free text),
followed by demos of nested menus, notes, an emoji picker and fuzzy matching.

To test a script without a window, put a fake on `NIMLAUNCH_BIN` that reads
stdin and prints the answer you want, or exits `1` to simulate Esc.

## Adding scripts to NimLaunch

Expose a script from the main launcher with a shortcut, then type its group:

```toml
[[shortcuts]]
group    = "scripts"
label    = "Audio Output"
base     = "bash ~/.config/nimlaunch/scripts/nimlaunch_audio.sh"
mode     = "shell"
run_mode = "spawn"
```

`:scripts audio` now opens the audio picker. Use `run_mode = "spawn"` so no
terminal window appears. See [Shortcuts and groups](groups-and-shortcuts.md).
Scripts also work from a compositor key binding, with no config at all.

## Example scripts

[`examples/`](../examples/README.md) has twelve scripts to use as they are or copy
from: audio, Bluetooth, calculator, clipboard, power, processes, screenshots, SSH,
Steam, Wi-Fi, window switching and a guided tour.
