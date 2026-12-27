# Themes

NimLaunch ships with 20 built-in themes, so a fresh install works without any theme configuration. Themes control the launcher colors.

- Browse and preview built-in themes with `:t` in the launcher.
- Print every theme name with `nimlaunch --list-themes`.
- Add your own themes, or override a built-in one, with `[[themes]]` blocks in `~/.config/nimlaunch/nimlaunch.toml`.
- The theme you pick is remembered between runs; a fresh install starts with `Default`.

Built-in themes are updated with NimLaunch releases. Because they are not copied into your configuration file, new and improved themes reach existing installs automatically.

## Theme Block

A `[[themes]]` block defines one theme. Example:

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

Fields:

- **`name`**: Label shown in the `:t` selector. Names are matched case-insensitively and must not be empty; blocks without a name are skipped with a warning.
- **`bgColorHex`**: Launcher background color.
- **`fgColorHex`**: Normal text color.
- **`highlightBgColorHex`**: Selected row background color.
- **`highlightFgColorHex`**: Selected row text color.
- **`borderColorHex`**: Border color.
- **`matchFgColorHex`**: Color used for matching characters. An empty value inherits the default match color (`#f8c291`).

Non-empty colors use `#RRGGBB` format. Invalid values fall back to built-in
rendering colors. A block without a name is skipped with a warning.

## Selecting a Theme

Use the built-in theme selector by typing:

`:t`

Then:
- Type to filter theme names.
- Use Up/Down to preview themes.
- Press `Enter` to keep the selected theme. NimLaunch stays open and saves it.
- Press `Esc` to discard the preview and close NimLaunch; the previous theme stays active.

## Persisted Theme

The theme you accept with `:t` is stored in
`${XDG_STATE_HOME:-~/.local/state}/nimlaunch/theme`, never in your configuration
file, so a config kept in git or on a read-only path stays untouched. Only
accepting a theme writes it: starting with a config that lacks the saved theme
(for example another `--config`) leaves it as it was. Without
that file, or when it names a theme that no longer exists, NimLaunch uses the
first theme, `Default`; in the second case it also prints a warning on stderr
naming the theme. Delete the file to go back to `Default`.

## Troubleshooting Theme Persistence

Common causes if a theme change does not persist:

- The state directory is not writable (NimLaunch prints a warning on stderr).
- The saved theme no longer exists in the theme list. NimLaunch then warns and falls back to `Default`; see [Removed Themes](#removed-themes).

If the TOML is invalid, NimLaunch prints a parse error on stderr and uses built-in defaults, including no custom `[[themes]]`, for that session.

## Custom and Overridden Themes

User `[[themes]]` blocks are applied on top of the built-in list:

- A block whose `name` matches a built-in theme (case-insensitive) **replaces** that theme in place.
- A block with any other name is **added** after the built-in themes.

The example above adds a new "My Theme". To change a built-in theme instead, reuse its name:

```toml
[[themes]]
name                = "Nord"
bgColorHex          = "#1b2028"
fgColorHex          = "#D8DEE9"
highlightBgColorHex = "#88C0D0"
highlightFgColorHex = "#1b2028"
borderColorHex      = "#4C566A"
matchFgColorHex     = ""
```

Older generated configuration files contain copies of 13 theme blocks. They keep working: each block overrides the built-in theme of the same name, so no duplicates appear. You can delete those blocks to receive future updates to those themes.

## Built-in Themes

These themes are available out of the box. Use the name shown in each heading with `:t` or in an overriding `[[themes]]` block. The listed colors are background, text, and highlight.

### Default

![Default](../screenshots/themes/Default.png)

`#2E3440` background · `#D8DEE9` text · `#88C0D0` highlight

### Ayu Dark

![Ayu Dark](../screenshots/themes/Ayu%20Dark.png)

`#0F1419` background · `#BFBDB6` text · `#59C2FF` highlight

### Catppuccin Latte

![Catppuccin Latte](../screenshots/themes/Catppuccin%20Latte.png)

`#EFF1F5` background · `#4C4F69` text · `#1E66F5` highlight

### Catppuccin Mocha

![Catppuccin Mocha](../screenshots/themes/Catppuccin%20Mocha.png)

`#1E1E2E` background · `#CDD6F4` text · `#89B4FA` highlight

### Dracula

![Dracula](../screenshots/themes/Dracula.png)

`#282A36` background · `#F8F8F2` text · `#BD93F9` highlight

### GitHub Dark

![GitHub Dark](../screenshots/themes/GitHub%20Dark.png)

`#0D1117` background · `#E6EDF3` text · `#388BFD` highlight

### GitHub Light

![GitHub Light](../screenshots/themes/GitHub%20Light.png)

`#FFFFFF` background · `#1F2328` text · `#0969DA` highlight

### Gruvbox Dark

![Gruvbox Dark](../screenshots/themes/Gruvbox%20Dark.png)

`#282828` background · `#EBDBB2` text · `#83A598` highlight

### Gruvbox Light

![Gruvbox Light](../screenshots/themes/Gruvbox%20Light.png)

`#FBF1C7` background · `#3C3836` text · `#83A598` highlight

### Iceberg

![Iceberg](../screenshots/themes/Iceberg.png)

`#323b3d` background · `#bdd6db` text · `#3e4c4f` highlight

### Monokai Pro

![Monokai Pro](../screenshots/themes/Monokai%20Pro.png)

`#2D2A2E` background · `#FCFCFA` text · `#78DCE8` highlight

### Nord

![Nord](../screenshots/themes/Nord.png)

`#2E3440` background · `#D8DEE9` text · `#88C0D0` highlight

### One Dark

![One Dark](../screenshots/themes/One%20Dark.png)

`#282C34` background · `#ABB2BF` text · `#61AFEF` highlight

### One Light

![One Light](../screenshots/themes/One%20Light.png)

`#FAFAFA` background · `#383A42` text · `#4078F2` highlight

### Palenight

![Palenight](../screenshots/themes/Palenight.png)

`#292D3E` background · `#EEFFFF` text · `#82AAFF` highlight

### Solarized Dark

![Solarized Dark](../screenshots/themes/Solarized%20Dark.png)

`#002B36` background · `#839496` text · `#268BD2` highlight

### Solarized Light

![Solarized Light](../screenshots/themes/Solarized%20Light.png)

`#FDF6E3` background · `#657B83` text · `#268BD2` highlight

### Synthwave 84

![Synthwave 84](../screenshots/themes/Synthwave%2084.png)

`#2A2139` background · `#FFFFFF` text · `#F92AAD` highlight

### Tokyo Night

![Tokyo Night](../screenshots/themes/Tokyo%20Night.png)

`#1A1B26` background · `#A9B1D6` text · `#7AA2F7` highlight

### Tokyo Night Light

![Tokyo Night Light](../screenshots/themes/Tokyo%20Night%20Light.png)

`#D5D6DB` background · `#343B58` text · `#34548A` highlight

## Removed Themes

Earlier releases built in 64 more themes. Their definitions are kept in
[`examples/themes-extra.toml`](../examples/themes-extra.toml): copy the
`[[themes]]` blocks you want into `~/.config/nimlaunch/nimlaunch.toml` and they
appear in `:t` again. If your saved theme is one of them, NimLaunch warns at
startup and uses `Default` until its block is back in your config.

## Reference Files

The built-in theme set is defined in:

- [`src/themes.nim`](../src/themes.nim)

The generated default configuration is embedded in:

- [`src/default_config.nim`](../src/default_config.nim)

The checked-in sample config lives at:

- [examples/nimlaunch.toml](../examples/nimlaunch.toml)

## Related Docs

- [Configuration](configuration.md)
- [Groups and Shortcuts](groups-and-shortcuts.md)
- [Dmenu Mode](dmenu.md)
