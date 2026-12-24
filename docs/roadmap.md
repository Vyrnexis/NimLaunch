# Roadmap

Ideas for later. Nothing here is started or promised.

## Several menus from one setup

Use NimLaunch as a command center: the normal launcher, a start menu behind a
panel icon, a power menu, a projects menu, each with its own look and content.

`--config PATH` already gives each menu its own file, but that file must hold
everything. Sharing shortcuts between menus takes a wrapper script that joins
two files before each launch.

### `include` in config files

A second config would list only what differs:

```toml
include = "nimlaunch.toml"

[window]
width = 440
max_visible_items = 16
```

To decide:

- Relative paths start from the including file's folder.
- For `[window]`, `[font]` and other sections, the including file wins key by key.
- `[[shortcuts]]`, `[[groups]]` and `[[themes]]`: add to the included ones, and
  replace an entry with the same prefix, group and label, or name?
- A menu may want only some shortcuts, such as one group. Is that a filter here,
  or a separate option?
- One file or a list, and whether includes can nest. Loops must be caught.
- A missing or invalid included file should warn and carry on, like other
  config errors.

### Placing a menu on Wayland

Wayland apps cannot place themselves, and the
[Start Menu docs](configuration.md#advanced-start-menu-mode) only offer
XWayland. SDL's `SDL_APP_ID` variable gives a menu its own app ID, so the
compositor can place it natively. Tested on Sway 1.12:

```bash
SDL_APP_ID=nimlaunch-menu nimlaunch --config ~/.config/nimlaunch/startmenu.toml
```

```
for_window [app_id="^nimlaunch-menu$"] floating enable, border none, move absolute position 8 46
```

- Add this to the Start Menu docs.
- Consider an `app_id` config key, so no environment variable is needed.

## Live preview in `--dmenu` menus

`:t` previews each theme as you move through the list, and `Esc` restores the
old one. Scripts cannot do this: they hear nothing until a row is chosen. An
option would run a command whenever the highlighted row changes:

```bash
nimlaunch --dmenu --index --on-highlight "set-wallpaper-preview"
```

A wallpaper menu could then change the background with the arrow keys, keep it
on `Enter`, and restore the old one on `Esc`. Audio outputs could be heard the
same way.

- The command gets the row's text, or its index with `--index`.
- Wait briefly (about 150 ms) before running it, so holding an arrow key does
  not start one command per row.
- Never run two at once: finish or drop the older one, so the last row wins.
- Decide whether the first row counts as highlighted when the menu opens.
- On `Esc` the exit status is already 1, so the script can do the restoring.
