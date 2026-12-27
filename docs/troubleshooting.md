# Troubleshooting

Start by running `nimlaunch` from a terminal: config mistakes, missing themes and
write errors are printed there.

## Starting and closing

**The hotkey does nothing.** Use the full path to the binary in the key binding.
Also check for options that no longer exist, such as `--verbose`.

**My config changes are ignored.** Close and reopen NimLaunch. If the file has a
TOML syntax error, NimLaunch prints it and uses the defaults for that session.
Your file is not changed.

**A shortcut or group never appears.** Its name may be taken: `s`, `c`, `t` and
`r` are built in, and a shortcut wins over a group of the same name. NimLaunch
prints a warning for each clash.

## Window

**It opens in the wrong place or on the wrong monitor on Wayland.** Ordinary
Wayland windows cannot place themselves. Turn on `layer_shell`; see
[Window placement](configuration.md#window-placement).

**Clicking another window does not close it.** With `layer_shell = true`
NimLaunch holds the keyboard while it is open. Press Esc or the hotkey.

**Black edges or slow repaints on Wayland.** Build with
`nim c -d:release -d:nimlaunchWindowDebug -o:./bin/nimlaunch src/nimlaunch.nim`.
It logs window events and redraws; attach the output to an
[issue](https://github.com/Vyrnexis/NimLaunch/issues).

## Text and icons

**Text is too small or in the wrong font.** Set `fontname` under `[font]`, for
example `"Noto Sans:size=16"`. Rows grow with the font.

**Chinese, Japanese, Korean or emoji show as boxes.** Install a font that has
them, such as `noto-fonts-cjk` or `noto-fonts-emoji`. NimLaunch finds it through
fontconfig.

**SVG icons are missing.** Your SDL3_image build needs SVG support.

## Search and commands

**`:s` says "File search needs fd or locate".** Install one of them. `locate`
also needs its database, usually built by `updatedb`.

**Terminal apps, `:r` or `!` do nothing.** Set `program` under
[`[terminal]`](configuration.md#terminal) to a terminal you have installed.

**The theme or launch history is forgotten.** `~/.local/state/nimlaunch` must be
writable. If the saved theme is no longer built in, see
[More themes](themes.md#more-themes).

**`--dmenu` shows an empty list.** It needs lines on standard input:
`printf 'one\ntwo\n' | nimlaunch --dmenu`.

## Building

**`cannot open file: sdl3` or `parsetoml`.** Build from the project root, so that
`config.nims` can add the included packages.
