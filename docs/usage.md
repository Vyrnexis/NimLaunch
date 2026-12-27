# Using NimLaunch

- [Searching apps](#searching-apps)
- [Commands](#commands)
- [Keys](#keys)
- [Mouse](#mouse)
- [Vim mode](#vim-mode)
- [Command line](#command-line)

## Searching apps

Just type. The best match is already selected, so Enter usually finishes the
job. Matched letters are highlighted. From strongest to weakest, a query matches:

| Match | Example |
| ----- | ------- |
| The whole name, or its start | `fire` → Firefox |
| Part of the name, better at the start of a word | `code` → Visual Studio Code |
| The first letters of its words | `vsc` → Visual Studio Code |
| Its letters in order | `ffx` → Firefox |
| Part of the name with one typo (3+ characters) | `fierfox` → Firefox |

An app's generic name, keywords and program name are searched too: `browser`
finds Firefox. These rank below good name matches. Apps you launch often or
recently get a boost, which fades over the months if you stop using them.

Two more kinds of result appear in the same list:

- **App actions**, such as "New Private Window". With 3 or more characters, the
  best app lists its actions when its name starts with your query. You can also
  search for one directly: `private`, or `firefox private`.
- **Your own commands**, from 3 characters: `reboot` finds `Reboot · :sys`. See
  [Finding commands](groups-and-shortcuts.md#finding-commands) for which ones
  appear.

Apps that need a terminal open in [your terminal](configuration.md#terminal).

## Commands

| Type | Effect |
| ---- | ------ |
| `:` | List every command. `:sy` narrows the list. Enter runs the selected one, or fills it in if it needs text or opens a menu |
| `:t` | Browse themes. ↑/↓ previews, Enter keeps the theme, Esc closes without changing it |
| `:s notes` | Find files and folders by name (2+ characters) |
| `:c sway` | Find a file in your config directory, up to two folders deep, by its path, such as `sway/config` |
| `:r htop` or `!htop` | Run a shell command in your terminal |
| `:g rust` | Run your own [shortcut](groups-and-shortcuts.md) |
| `:sys lock` | Search one of your own [groups](groups-and-shortcuts.md#groups) |

**File search** uses `fd` if it is installed, otherwise `locate`. With `fd` it
searches your home directory, including hidden and git-ignored files, but not
`.git`, `.cache`, `node_modules` or `Trash`. `locate` finds whatever its database
holds. Folders end in `/`. Enter opens a result and Shift+Enter opens the folder
it is in.

## Keys

| Key | Effect |
| --- | ------ |
| Enter | Run the selected row |
| Shift+Enter | On a `:s` result, open its folder. In [dmenu mode](dmenu.md#free-text), return the typed text |
| Esc | Close NimLaunch |
| ↑ / ↓, Shift+Tab / Tab, Ctrl+P / Ctrl+N | Move up / down |
| Page Up / Page Down | Move by one page |
| Home / End | First / last row |
| ← / → | Move the text cursor |
| Ctrl+A / Ctrl+E | Start / end of the text |
| Backspace or Ctrl+H, Delete | Delete the character before / after the cursor |
| Ctrl+W | Delete the word before the cursor |
| Ctrl+U | Delete everything before the cursor |
| Ctrl+V, Shift+Insert | Paste |

NimLaunch also closes when you press its hotkey again or when its window loses
focus.

## Mouse

Click a row to select it, then click it again to run it, or double-click. The
wheel moves the selection.

## Vim mode

Turn it on with `vim_mode = true` under `[input]`. NimLaunch then opens in normal
mode, where letters are commands:

| Key | Effect |
| --- | ------ |
| `j` / `k` | Move down / up |
| `gg` / `G` | First / last row |
| `l` or Enter | Run the selected row |
| `h` | Delete the last character of the query |
| `/` | Open the command bar to search |
| `:` or `!` | Open the command bar with that prefix |
| Esc | Close NimLaunch |

In the command bar, type as usual; the arrow, Tab and text editing keys above
all work. Enter runs the selected row. Esc closes the bar and keeps the narrowed
list, so you can go on with `j` and `k`. Backspace in an empty bar also closes it.

## Command line

| Option | Effect |
| ------ | ------ |
| `-c`, `--config PATH` | Use another config file. It is created if it does not exist |
| `--list-themes` | Print the theme names |
| `--dry-run` | Print the chosen action instead of running it |
| `--dmenu` | Choose from lines on standard input. See [Dmenu mode](dmenu.md) |
| `-p`, `--prompt TEXT` | With `--dmenu`: the prompt to show |
| `--index` | With `--dmenu`: print the line number, counted from 0, instead of the text |
| `--input` | With `--dmenu`: Enter returns the typed text |
| `--password` | With `--dmenu`: ask for a hidden value |
| `-i` | Accepted for dmenu compatibility; matching always ignores case |
| `-v`, `--version` | Print the version |
| `-h`, `--help` | Print a summary of the options |

`--config` lets one setup hold several menus, each on its own key. Every file is
complete on its own; nothing is shared between them except the chosen theme and
the launch history.
