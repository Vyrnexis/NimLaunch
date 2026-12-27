# Themes

Type `:t` in NimLaunch, move through the list to preview, and press Enter to keep
a theme. Esc closes NimLaunch and leaves the old theme in place.
`nimlaunch --list-themes` prints the names.

- [Built-in themes](#built-in-themes)
- [Make your own](#make-your-own)
- [More themes](#more-themes)
- [Where the choice is saved](#where-the-choice-is-saved)

## Built-in themes

| | |
| :---: | :---: |
| ![Default](../screenshots/themes/Default.png) | ![Ayu Dark](../screenshots/themes/Ayu%20Dark.png) |
| **Default** | **Ayu Dark** |
| ![Catppuccin Latte](../screenshots/themes/Catppuccin%20Latte.png) | ![Catppuccin Mocha](../screenshots/themes/Catppuccin%20Mocha.png) |
| **Catppuccin Latte** | **Catppuccin Mocha** |
| ![Dracula](../screenshots/themes/Dracula.png) | ![GitHub Dark](../screenshots/themes/GitHub%20Dark.png) |
| **Dracula** | **GitHub Dark** |
| ![GitHub Light](../screenshots/themes/GitHub%20Light.png) | ![Gruvbox Dark](../screenshots/themes/Gruvbox%20Dark.png) |
| **GitHub Light** | **Gruvbox Dark** |
| ![Gruvbox Light](../screenshots/themes/Gruvbox%20Light.png) | ![Iceberg](../screenshots/themes/Iceberg.png) |
| **Gruvbox Light** | **Iceberg** |
| ![Monokai Pro](../screenshots/themes/Monokai%20Pro.png) | ![Nord](../screenshots/themes/Nord.png) |
| **Monokai Pro** | **Nord** |
| ![One Dark](../screenshots/themes/One%20Dark.png) | ![One Light](../screenshots/themes/One%20Light.png) |
| **One Dark** | **One Light** |
| ![Palenight](../screenshots/themes/Palenight.png) | ![Solarized Dark](../screenshots/themes/Solarized%20Dark.png) |
| **Palenight** | **Solarized Dark** |
| ![Solarized Light](../screenshots/themes/Solarized%20Light.png) | ![Synthwave 84](../screenshots/themes/Synthwave%2084.png) |
| **Solarized Light** | **Synthwave 84** |
| ![Tokyo Night](../screenshots/themes/Tokyo%20Night.png) | ![Tokyo Night Light](../screenshots/themes/Tokyo%20Night%20Light.png) |
| **Tokyo Night** | **Tokyo Night Light** |

## Make your own

Add a `[[themes]]` block to `~/.config/nimlaunch/nimlaunch.toml` and it appears in
`:t`:

```toml
[[themes]]
name                = "My Theme"
bgColorHex          = "#111111"
fgColorHex          = "#f0f0f0"
highlightBgColorHex = "#2a2a2a"
highlightFgColorHex = "#ffffff"
borderColorHex      = "#555555"
matchFgColorHex     = "#ff8c42"
```

| Field | Colors |
| ----- | ------ |
| `name` | Required. The name shown in `:t` |
| `bgColorHex` | Window background |
| `fgColorHex` | Text |
| `highlightBgColorHex` | Background of the selected row |
| `highlightFgColorHex` | Text of the selected row |
| `borderColorHex` | Border |
| `matchFgColorHex` | Matched letters. Leave it empty for the default, `#f8c291` |

Write colors as `#RRGGBB`.

**To change a built-in theme**, use its name. Your block replaces it completely,
so include every color. The values to start from are in
[`src/themes.nim`](../src/themes.nim).

Config files from older versions contain copies of 13 themes. These still replace
the built-in ones; delete them to get the current versions.

## More themes

Versions before 0.14 had 64 more themes. They are now in
[`examples/themes-extra.toml`](../examples/themes-extra.toml): copy the blocks you
like into your config.

If your saved theme is one of them, NimLaunch prints a warning and uses `Default`
until you add its block.

## Where the choice is saved

The name goes in `~/.local/state/nimlaunch/theme`, not in your config, so a config
kept in git stays unchanged. Delete the file to return to `Default`.
