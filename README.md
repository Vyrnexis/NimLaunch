# NimLaunch

A keyboard-first launcher for Wayland and X11, written in Nim on SDL3. Press a
hotkey, type a few letters, press Enter.

| | |
| :---: | :---: |
| ![Searching applications](screenshots/search.png) | ![The command list](screenshots/commands.png) |
| Apps and their actions, as you type | `:` lists every command |
| ![Recent and installed applications](screenshots/home.png) | ![Theme preview](screenshots/themes.png) |
| Opens with your recent apps first, then the rest | `:t` previews themes live |

## What it does

- **Finds apps the way you type them.** `ffx`, `fierfox` and `browser` all find
  Firefox, and the apps you use most move up.
- **Runs your own commands.** Web searches, shell commands, files and grouped
  menus such as `:sys`, all from one TOML file.
- **Searches files** (`:s`), opens config files (`:c`) and runs shell commands
  (`!`).
- **Works as a menu for scripts.** `nimlaunch --dmenu` picks from standard input,
  with icons, free text and password entry. Ten
  [example scripts](examples/README.md) cover Wi-Fi, audio, clipboard and more.
- **Fits your desktop.** 20 built-in themes, your icon theme, optional Vim keys,
  and native Wayland and X11 windows.

## Install

**Arch Linux** ([AUR](https://aur.archlinux.org/packages/nimlaunch-bin)):

```bash
yay -S nimlaunch-bin
```

**Other distributions:** install SDL3, SDL3_ttf, SDL3_image and a font, then take
the binary from the
[releases page](https://github.com/Vyrnexis/NimLaunch/releases) or build it:

```bash
git clone https://github.com/Vyrnexis/NimLaunch.git
cd NimLaunch
nimble build        # creates ./bin/nimlaunch
```

[Installing](docs/install.md) has the package names for each distribution and
the other build options.

## First steps

1. Bind `nimlaunch` to a key. In Hyprland, for example:
   `bind = SUPER, SPACE, exec, nimlaunch`. See
   [Bind a hotkey](docs/install.md#bind-a-hotkey) for other desktops.
2. Press it and type. Enter runs the selected row; Esc, the same hotkey or
   clicking another window closes the launcher.
3. Type `:` to see every command.

| Type | To |
| ---- | -- |
| `fire` | Find an app, one of its actions, or one of your commands |
| `:s notes` | Search files and folders (needs `fd` or `locate`) |
| `:c sway` | Open a file from `~/.config` |
| `!htop` or `:r htop` | Run a command in your terminal |
| `:t` | Preview and choose a theme |
| `:g rust` | Use a shortcut, here a Google search |
| `:sys` | Open a group, here lock, suspend, reboot and so on |

The first run creates `~/.config/nimlaunch/nimlaunch.toml`. Edit it to add your
own shortcuts and change the look, then open NimLaunch again.

## Documentation

| Guide | Covers |
| ----- | ------ |
| [Installing](docs/install.md) | Packages, building, hotkeys, upgrading |
| [Using NimLaunch](docs/usage.md) | Search, commands, keys, Vim mode, command line |
| [Configuration](docs/configuration.md) | Every setting, window placement, file locations |
| [Shortcuts and groups](docs/groups-and-shortcuts.md) | Your own commands and menus |
| [Themes](docs/themes.md) | Built-in themes and making your own |
| [Dmenu mode](docs/dmenu.md) | Menus for scripts |
| [Examples](examples/README.md) | A sample config and twelve scripts |
| [Troubleshooting](docs/troubleshooting.md) | Common problems and fixes |
| [Roadmap](docs/roadmap.md) | Ideas for later |

## Related

[NimLaunch-X11](https://github.com/Vyrnexis/NimLaunch-X11) is the original,
smaller X11-only version.

Released under the [MIT license](LICENSE).
