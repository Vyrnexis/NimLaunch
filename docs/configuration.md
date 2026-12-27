# Configuration

NimLaunch reads `~/.config/nimlaunch/nimlaunch.toml` and creates it on first run.
The new file is a working tour: web searches, a command, menus for power, volume
and folders, and a search that offers several sites. Type `:config` to open it. An
existing file is never changed; to get the new one, rename yours and start
NimLaunch.
Every setting is optional. Changes apply the next time NimLaunch opens.

```toml
[window]
width = 600
max_visible_items = 8

[font]
fontname = "JetBrains Mono:size=15"
```

- [Settings](#settings): [window](#window), [font](#font), [input](#input),
  [terminal](#terminal), [border](#border), [icons](#icons)
- [Window placement](#window-placement)
- [Files](#files)
- [When something is wrong](#when-something-is-wrong)

Shortcuts, groups and themes go in the same file and have their own guides:
[Shortcuts and groups](groups-and-shortcuts.md) and [Themes](themes.md). For a
complete file, see [`examples/nimlaunch.toml`](../examples/nimlaunch.toml).

## Settings

Numbers outside the range are moved to the nearest allowed value.

### `[window]`

| Key | Default | Meaning |
| --- | ------- | ------- |
| `width` | `500` | Window width in pixels, 200–4000 |
| `max_visible_items` | `10` | Rows shown before the list scrolls, 1–100. Reduced on small screens |
| `line_height` | `22` | Minimum row height in pixels, 12–200. Rows are never smaller than the font and icons need |
| `show_clock` | `true` | Show the clock in the corner |
| `opacity` | `1.0` | 0.1–1.0. Some compositors ignore it |
| `center` | `true` | Center the window horizontally. `false` uses `position_x` and `position_y` |
| `vertical_align` | `"one-third"` | With `center = true`: `"top"`, `"one-third"` or `"center"` |
| `position_x`, `position_y` | `20`, `500` | With `center = false`: distance in pixels from the left and top |
| `display` | `0` | Monitor number; 0 is the primary one |
| `layer_shell` | `false` | Wayland: let NimLaunch place itself. See [Window placement](#window-placement) |
| `app_id` | `""` | Wayland app ID or X11 window class, for compositor rules. With `layer_shell` it is the layer namespace |
| `video_driver` | `""` | `"wayland"` or `"x11"` forces that backend; empty chooses automatically |

The window height follows from the font, icons and number of rows.

### `[font]`

| Key | Default | Meaning |
| --- | ------- | ------- |
| `fontname` | `"Dejavu:size=16"` | Font family and size, as `"Family:size=N"` |

Characters the font lacks, such as emoji or Chinese, are drawn with another
installed font.

### `[input]`

| Key | Default | Meaning |
| --- | ------- | ------- |
| `prompt` | `"> "` | Text before the query |
| `cursor` | `"_"` | Character that marks the cursor |
| `vim_mode` | `false` | [Vim-style keys](usage.md#vim-mode) |

### `[terminal]`

| Key | Default | Meaning |
| --- | ------- | ------- |
| `program` | `""` | Terminal for `:r`, `!`, terminal apps and shell shortcuts. May include arguments |

If it is empty or not installed, NimLaunch uses `$TERMINAL`, then the first it
finds of `kitty`, `alacritty`, `wezterm`, `foot`, `gnome-terminal`, `konsole`,
`xfce4-terminal` and `xterm`.

### `[border]`

| Key | Default | Meaning |
| --- | ------- | ------- |
| `width` | `2` | Border thickness in pixels, 0–64. `0` removes it |

### `[icons]`

| Key | Default | Meaning |
| --- | ------- | ------- |
| `enabled` | `true` | Show icons |

NimLaunch uses your desktop's icon theme. To choose another one, set the
`ICON_THEME` environment variable.

## Window placement

On X11, `center`, `vertical_align`, `position_x`, `position_y` and `display` all
work directly. On Wayland the compositor places ordinary windows, so there you
have three options.

**1. Layer shell** (KDE Plasma, Sway, Hyprland, niri). This is the protocol panels
use, and all the settings above work with it:

```toml
[window]
layer_shell = true
```

NimLaunch then holds the keyboard while it is open, so clicking another window may
not close it. With `display = 0` the compositor picks the monitor. GNOME does not
support it; NimLaunch prints a warning and opens a normal window.

**2. A compositor rule.** Give the window an ID and match it, for example in Sway:

```toml
[window]
app_id = "nimlaunch-menu"
```

```
for_window [app_id="^nimlaunch-menu$"] floating enable, border none, move absolute position 8 46
```

**3. XWayland**, with `video_driver = "x11"`.

Use `app_id` and `video_driver` rather than the `SDL_APP_ID` and
`SDL_VIDEO_DRIVER` environment variables. Every app you launch would inherit the
variables. If a variable is set, it wins over the key.

### Example: a start menu

Put this in `~/.config/nimlaunch/startmenu.toml` for a menu in the top left
corner, below a panel:

```toml
[window]
layer_shell = true    # leave out on X11
center = false
position_x = 15
position_y = 45
```

Then have a panel button run
`nimlaunch --config ~/.config/nimlaunch/startmenu.toml`.

## Files

| Path | Holds |
| ---- | ----- |
| `~/.config/nimlaunch/nimlaunch.toml` | Your configuration |
| `~/.local/state/nimlaunch/usage.json` | How often and when you launched each app |
| `~/.local/state/nimlaunch/theme` | The theme chosen with `:t` |
| `~/.cache/nimlaunch/` | The app list, the font path and a lock file. Safe to delete while NimLaunch is closed |

`XDG_CONFIG_HOME`, `XDG_STATE_HOME` and `XDG_CACHE_HOME` are respected. Apps come
from the `applications` folders in `XDG_DATA_HOME` and `XDG_DATA_DIRS`, and from
Flatpak. New and removed apps are picked up automatically.

## When something is wrong

NimLaunch never changes a config file that exists. Problems are printed to the
terminal:

| Problem | Result |
| ------- | ------ |
| The file is not valid TOML | The defaults are used for this session |
| A section has the wrong form | That section is ignored |
| A shortcut, group or theme block is broken | That block is skipped |
| A value has the wrong type | The default is used |
| A key is unknown | It is ignored without a message |

See also [Troubleshooting](troubleshooting.md).
