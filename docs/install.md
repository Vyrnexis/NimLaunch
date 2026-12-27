# Installing

- [Arch Linux](#arch-linux)
- [Release binary](#release-binary)
- [Build from source](#build-from-source)
- [Bind a hotkey](#bind-a-hotkey)
- [Upgrading to 0.14](#upgrading-to-014)

NimLaunch needs SDL3, SDL3_ttf, SDL3_image and at least one font. `fd` or
`locate` is optional and enables file search (`:s`).

## Arch Linux

The AUR package installs the release binary and everything it needs:

```bash
yay -S nimlaunch-bin     # or: paru -S nimlaunch-bin
```

## Release binary

Releases contain an x86_64 Linux binary. Install the libraries first:

| Distribution | Command |
| ------------ | ------- |
| Arch | `sudo pacman -S --needed sdl3 sdl3_ttf sdl3_image ttf-dejavu` |
| Ubuntu 25.10 and later | `sudo apt install libsdl3-dev libsdl3-ttf-dev libsdl3-image-dev fonts-dejavu-core` |
| openSUSE Tumbleweed, Slowroll | `sudo zypper install SDL3-devel SDL3_ttf-devel SDL3_image-devel dejavu-fonts` |
| Solus | `sudo eopkg it sdl3-devel sdl3-ttf-devel sdl3-image-devel` |

These are the development packages, so they also cover building from source. On
openSUSE Leap, `zypper search sdl3` shows the names if they differ.

Then download `nimlaunch` from the
[releases page](https://github.com/Vyrnexis/NimLaunch/releases) and put it on
your `PATH`:

```bash
install -Dm755 nimlaunch ~/.local/bin/nimlaunch
```

The `.tar.gz` on the same page holds the binary, the README and the examples,
and comes with a checksum file.

## Build from source

You need Nim 2.0 or later with Nimble, a C compiler, and the libraries above.
The Nim packages NimLaunch uses are included in `packages/`.

```bash
git clone https://github.com/Vyrnexis/NimLaunch.git
cd NimLaunch
nimble build
install -Dm755 bin/nimlaunch ~/.local/bin/nimlaunch
```

| Command | Result (always `./bin/nimlaunch`) |
| ------- | ------ |
| `nimble build` | Release build for this computer's CPU |
| `nimble nimGeneric` | Release build that runs on any x86_64 CPU |
| `nimble nimDebug` | Debug build |
| `nimble zigRelease`, `zigGeneric`, `zigDebug` | The same three, compiled with Zig |
| `nimble test` | Runs the test suites |
| `nimble clean` | Removes build output |

The Zig builds need `zig` on your `PATH`; the included `zigcc` wrapper is used
automatically. For other compiler flags, run Nim from the project root:

```bash
nim c -d:release -o:./bin/nimlaunch src/nimlaunch.nim
```

## Bind a hotkey

NimLaunch has no background process: a key binding starts it, and pressing the
key again closes it.

| Desktop | Binding |
| ------- | ------- |
| Hyprland | `bind = SUPER, SPACE, exec, nimlaunch` |
| Sway | `bindsym $mod+space exec nimlaunch` |
| i3 | `bindsym $mod+space exec --no-startup-id nimlaunch` |
| niri | `Mod+Space { spawn "nimlaunch"; }` |
| KDE Plasma | System Settings → Keyboard → Shortcuts → Add New → Command |
| GNOME | Settings → Keyboard → View and Customize Shortcuts → Custom Shortcuts |

If the binding does nothing, use the full path, such as
`/home/you/.local/bin/nimlaunch`: a desktop session may not have `~/.local/bin`
on its `PATH`.

## Upgrading to 0.14

Your config file keeps working. Three things changed:

- **Launch history and the chosen theme** moved from `~/.cache/nimlaunch` to
  `~/.local/state/nimlaunch`. The old files are read until new ones exist. Before
  deleting them, launch an app and pick a theme once.
- **64 of the 84 built-in themes** moved to
  [`examples/themes-extra.toml`](../examples/themes-extra.toml). If you use one,
  copy its block into your config. See
  [More themes](themes.md#more-themes).
- **`--verbose`** is gone. Remove it from key bindings and scripts, because an
  unknown option stops NimLaunch from starting.
