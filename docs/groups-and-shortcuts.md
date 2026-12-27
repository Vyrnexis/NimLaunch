# Shortcuts and groups

A **shortcut** runs a web search, command or file from a short prefix: `:g rust`.
A **group** collects shortcuts in one menu: `:sys` lists lock, suspend, reboot and
so on. Both live in `~/.config/nimlaunch/nimlaunch.toml`.

- [Your first shortcut](#your-first-shortcut)
- [Shortcut fields](#shortcut-fields)
- [Using the typed text](#using-the-typed-text)
- [Groups](#groups)
- [Confirmation](#confirmation)
- [Finding commands](#finding-commands)

## Your first shortcut

```toml
[[shortcuts]]
prefix = "gh"
label  = "Search GitHub: "
base   = "https://github.com/search?q={query}"
```

Reopen NimLaunch and type `:gh nim launcher`. Two more, a command and a folder:

```toml
[[shortcuts]]
prefix = "ssh"
label  = "SSH to: "
base   = "ssh {query}"
mode   = "shell"

[[shortcuts]]
prefix = "docs"
label  = "Open Documents: "
base   = "~/Documents/{query}"
mode   = "file"
```

## Shortcut fields

| Field | Default | Meaning |
| ----- | ------- | ------- |
| `base` | required | The URL, command or path |
| `prefix` | | What you type after `:`. Case and surrounding colons do not matter: `gh` and `":gh"` are the same |
| `group` | | Put the shortcut in this [group](#groups) instead; `prefix` is then ignored |
| `label` | | Text shown in the list |
| `mode` | `"url"` | `"url"`, `"shell"` or `"file"` |
| `run_mode` | `"terminal"` | Shell only: `"terminal"` opens your terminal, `"spawn"` runs in the background |
| `stay_open` | `false` | Keep NimLaunch open afterwards, for example for volume steps |
| `confirm` | `false` | [Ask first](#confirmation) |

Every shortcut needs `base` and either `prefix` or `group`; otherwise it is
skipped.

**Modes:** `url` opens your browser or whichever app handles the address. `shell`
runs a command. `file` opens a file or folder in its default app; if it does not
exist, NimLaunch says "Not found" and stays open.

**Names that are taken:** `s`, `c`, `t` and `r` are built in, and a shortcut
prefix wins over a group of the same name. NimLaunch prints a warning in the
terminal for each clash.

## Using the typed text

`{query}` in `base` is replaced by what you type after the prefix. How it is
inserted depends on the mode:

| Mode | Inserted as |
| ---- | ----------- |
| `url` | URL-encoded, with spaces as `%20` |
| `shell` | Quoted for the shell, so do not add your own quotes |
| `file` | As typed; `~` works |

Without `{query}`, the text is added to the end of `base`. In `shell` mode a space
is put before it, so `:cb img` runs your `clip.sh` as `clip.sh img`.

A shortcut that needs no text runs as soon as you pick it. One that needs text (it
has `{query}`, or `base` ends in a space or `=`) waits for you to type it.

## Groups

Give shortcuts the same `group` and they form a menu. No other setup is needed:

```toml
[[shortcuts]]
group    = "sys"
label    = "Lock"
base     = "loginctl lock-session"
mode     = "shell"
run_mode = "spawn"

[[shortcuts]]
group    = "sys"
label    = "Suspend"
base     = "systemctl suspend"
mode     = "shell"
run_mode = "spawn"
```

`:sys` lists both, and `:sys lo` narrows the list to Lock.

### Groups that take text

By default, text after the group name filters the list. With
`query_mode = "pass"` it is given to the entries instead, as `{query}`:

```toml
[[groups]]
name = "svc"
query_mode = "pass"

[[shortcuts]]
group = "svc"
label = "Status: "
base  = "systemctl status {query}"
mode  = "shell"

[[shortcuts]]
group = "svc"
label = "Log: "
base  = "journalctl -u {query} -b"
mode  = "shell"
```

`:svc sshd` lists both actions, ready to run for `sshd`. Before you type a
name, `:svc` shows what is available.

## Confirmation

`confirm = true` protects commands you do not want to run by accident:

```toml
[[shortcuts]]
group    = "sys"
label    = "Shutdown"
base     = "systemctl poweroff"
mode     = "shell"
run_mode = "spawn"
confirm  = true
```

Choosing it shows `Cancel`, already selected, and `Yes: Shutdown`. Cancel returns
to the row you came from. The default config does this for Shutdown, Reboot and
Logout.

## Finding commands

**Type `:`** to list the built-in commands, your shortcuts and your groups. `:sy`
finds commands that start with those letters and `:theme` searches the
descriptions. Enter runs the selected command, or fills it in when it needs more
text or opens a menu. If one command begins with another, such as `:g` and `:gh`,
typing the short one shows both.

**Or search for the label.** Three characters are enough: `reboot` shows
`Reboot · :sys` among the apps. The text must appear in the label as you typed
it, and matching apps come first. Only shortcuts that need no text are listed,
which means:

- they have a `label`,
- `base` has no `{query}` and does not end in a space or `=`, and
- they are not in a `pass` group.
