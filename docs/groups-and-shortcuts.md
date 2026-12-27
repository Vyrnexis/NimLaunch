# Groups and Shortcuts

NimLaunch supports two related configuration concepts for organizing commands:

- **Shortcuts**: Actions triggered by a prefix or by selecting a grouped entry.
- **Groups**: Named collections used to organize shortcuts.

These are declared in
`${XDG_CONFIG_HOME:-~/.config}/nimlaunch/nimlaunch.toml`.

## Shortcut Fields

```toml
[[shortcuts]]
prefix = ":g"
label  = "Search Google: "
base   = "https://www.google.com/search?q={query}"
mode   = "url"
```

| Field | Default | Meaning |
| ----- | ------- | ------- |
| `prefix` | | Trigger typed after `:`. Leading/trailing `:` are optional and case is ignored, so `":g"`, `"g"`, `"g:"` and `"G"` are the same. Ignored when `group` is set |
| `group` | | Attach the shortcut to a group instead of giving it its own prefix |
| `label` | | Text shown in the results list |
| `base` | required | URL, shell command or path, with an optional `{query}` placeholder |
| `mode` | `"url"` | `"url"`, `"shell"` or `"file"`; any other value means `url` |
| `run_mode` | `"terminal"` | Shell mode only: `"terminal"` runs in your terminal, `"spawn"` runs in the background with no terminal |
| `stay_open` | `false` | Keep NimLaunch open after the action succeeds (any mode) |
| `confirm` | `false` | Ask before running (see [Confirmation](#confirmation)) |

A shortcut needs `base` and either a `prefix` or a `group`; otherwise it is
skipped. The built-in prefixes `s`, `c`, `t` and `r` always win
over a shortcut or group with the same name, and a shortcut prefix wins over a
group of the same name. NimLaunch prints a warning on stderr for each such
unreachable name at startup.

## Prefix Shortcuts

```toml
[[shortcuts]]
prefix = ":w"
label  = "Search Wiki: "
base   = "https://en.wikipedia.org/wiki/Special:Search?search={query}"
mode   = "url"
```

Usage: `:w nim language`

### The `{query}` placeholder

Text after the prefix replaces every `{query}` in `base`. If `base` has no
placeholder, the query is appended to the end, so end `base` with any needed
separator (a trailing space is kept). Without a placeholder, an empty query
appends nothing. How the query is inserted depends on `mode`:

| Mode | Query inserted as |
| ---- | ----------------- |
| `url` | URL-encoded (spaces as `%20`) |
| `shell` | Shell-quoted for you (do not add quotes around `{query}`) |
| `file` | Raw text; `~` is expanded afterwards |

## Shortcut Modes

### URL
Opens the URL with your default handler.

```toml
[[shortcuts]]
prefix = ":y"
label  = "Search YouTube: "
base   = "https://www.youtube.com/results?search_query={query}"
mode   = "url"
```

### Shell
Runs `base` as a shell command. With `run_mode = "terminal"` (default) it opens
in your terminal; with `run_mode = "spawn"` it runs in the background.

```toml
[[shortcuts]]
prefix   = ":term"
label    = "Open btop: "
base     = "btop"
mode     = "shell"
run_mode = "terminal"
```

### File
Opens a file or directory with the default handler. The path must exist after
`~` expansion, otherwise NimLaunch shows "Not found" and stays open.

```toml
[[shortcuts]]
prefix = ":docs"
label  = "Open Docs: "
base   = "~/Documents/{query}"
mode   = "file"
```


## Groups

A group is a named menu of shortcuts reached with one prefix (`:sys`). Give a
shortcut a `group` and it joins that group; its own `prefix` is ignored. Group
names are lowercased.

Groups referenced by shortcuts are created automatically with the default
`filter` behavior. A `[[groups]]` block is only needed to set
`query_mode = "pass"`.

```toml
[[shortcuts]]
group     = "sys"
label     = "Lock"
base      = "loginctl lock-session"
mode      = "shell"
run_mode  = "spawn"
stay_open = false
```

Usage: `:sys lock`. A shortcut prefix with the same name as a group wins over the
group.

## Group Query Modes

| `query_mode` | Typed text after the group name |
| ------------ | -------------------------------- |
| `filter` (default) | Filters the group's entries by label (fuzzy). `{query}` is replaced with empty text when you run an entry |
| `pass` | Is not used for filtering; it is substituted into every entry's `{query}`. Also accepted as `passthrough` or `pass-through` |

### filter

`:sys re` narrows the list to entries matching "re" (such as Reboot). Use this
for a fixed set of actions. An entry without a `label` is matched and shown by
its `base`.

### pass

Every entry is shown with the query applied, and nothing is shown until you
type a query. Use it when the typed text is an argument. Declare the group
explicitly:

```toml
[[groups]]
name = "svc"
query_mode = "pass"

[[shortcuts]]
group = "svc"
label = "systemctl status: "
base  = "systemctl status {query}"
mode  = "shell"

[[shortcuts]]
group = "svc"
label = "systemctl cat: "
base  = "systemctl cat {query}"
mode  = "shell"
```

Usage: `:svc ssh` lists both entries; choosing the first runs
`systemctl status ssh` in your terminal.

## Finding Commands

### From the normal search

Type at least 3 characters of a shortcut's label, without any prefix. The row
shows where it comes from, such as `Shutdown · :sys` or `Steam games · :st`, and
runs exactly as it does there. The query has to occur in the label as written
(no typo or initials matching), and the row ranks below apps that match as well.

Only entries that need no argument appear: they have a `label`, `base` has no
`{query}` and does not end in a space or `=`, and they are not in a `pass`
group.

### The command list

`:` on its own lists the built-in commands (`:t`, `:s`, `:c`, `:r`), your prefix
shortcuts and your groups. A word that is no command narrows the list: `:sy`
matches command names by their start, `:theme` matches descriptions. `Enter`
puts the command and a space into the input, ready for its argument (in Vim
mode, in the command bar). In `--dmenu` mode `:` is ordinary text.

## Confirmation

```toml
[[shortcuts]]
group    = "sys"
label    = "Shutdown"
base     = "systemctl poweroff"
mode     = "shell"
run_mode = "spawn"
confirm  = true
```

Choosing the entry, from any view, shows `Cancel` (selected) and
`Yes: <label>`. `Yes` runs it, `Cancel` goes back to the list, typing searches
again and `Esc` exits. The default config sets this for Shutdown, Reboot and
Logout.

## Related Documentation

- [Themes](themes.md)
- [Configuration](configuration.md)
- [Dmenu Mode](dmenu.md)
