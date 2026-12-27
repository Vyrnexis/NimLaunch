# ── Default config file written on first run ────────────────────────────
const defaultToml* = """
# NimLaunch configuration
#
# Every setting is optional: delete a line and its default is used.
# Changes apply the next time NimLaunch opens. To edit this file, type `:config`.
#
# Try these in NimLaunch:
#   fire           find an app                 :            list every command
#   :s notes       find files and folders      :t           browse themes
#   :r htop        run a command (or !htop)    :c sway      find a config file
#   :g rust        your shortcuts, below       :sys         your groups, below
#
# Guides: https://github.com/Vyrnexis/NimLaunch#documentation

# ── Look and feel ───────────────────────────────────────────────────────

[window]
width = 500                    # pixels
max_visible_items = 10         # rows shown before the list scrolls
line_height = 22               # minimum row height in pixels
show_clock = true
opacity = 1.0                  # 0.1 - 1.0; some compositors ignore it
center = true                  # false: use position_x and position_y
vertical_align = "one-third"   # when centered: "top", "one-third" or "center"
position_x = 20
position_y = 500
display = 0                    # monitor when centered; 0 is the primary one
layer_shell = false            # Wayland: true lets NimLaunch place itself (not on GNOME)
app_id = ""                    # Wayland app ID / X11 class, for compositor rules
video_driver = ""              # "" (automatic), "wayland" or "x11"

[font]
fontname = "Dejavu:size=16"    # "Font Family:size=N"

[input]
prompt = "> "
cursor = "_"
vim_mode = false               # true: move with h j k l, search with /

[terminal]
program = ""                   # e.g. "kitty"; empty finds an installed one

[border]
width = 2                      # 0 removes the border

[icons]
enabled = true

# ── Shortcuts ───────────────────────────────────────────────────────────
# A shortcut runs when you type its prefix after a colon: `:g rust`.
#
#   prefix     what you type after the colon
#   label      the text shown in the list
#   base       the address, command or path; {query} becomes what you type
#   mode       "url" (default), "shell" for a command, "file" for a file or folder
#   run_mode   for commands: "terminal" (default) or "spawn" for no window
#   confirm    true asks "Cancel / Yes" first
#   stay_open  true keeps NimLaunch open, to run it again
#   group      puts it in a menu instead of giving it a prefix (see Groups)
#
# A shortcut without {query} runs as soon as you pick it. You can also find it
# by its label in the normal search: try `downloads` or `reboot`. If `base` ends
# in a space or "=", NimLaunch waits for text and adds it at the end.

# Web searches: `:g rust`
[[shortcuts]]
prefix = "g"
label  = "Search Google: "
base   = "https://www.google.com/search?q={query}"

[[shortcuts]]
prefix = "w"
label  = "Search Wikipedia: "
base   = "https://en.wikipedia.org/wiki/Special:Search?search={query}"

[[shortcuts]]
prefix = "y"
label  = "Search YouTube: "
base   = "https://www.youtube.com/results?search_query={query}"

# A command in a terminal: `:man ls`. {query} is quoted for you.
[[shortcuts]]
prefix = "man"
label  = "Manual page: "
base   = "man {query}"
mode   = "shell"

# A file, opened in its default app
[[shortcuts]]
prefix = "config"
label  = "NimLaunch settings"
base   = "~/.config/nimlaunch/nimlaunch.toml"
mode   = "file"

# ── Groups ──────────────────────────────────────────────────────────────
# Shortcuts with the same `group` form a menu. `:sys` opens this one and
# `:sys re` narrows it to Reboot. Nothing else is needed to create a group.
# The names s, c, t and r are taken by the built-in commands.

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

[[shortcuts]]
group    = "sys"
label    = "Shutdown"
base     = "systemctl poweroff"
mode     = "shell"
run_mode = "spawn"
confirm  = true

[[shortcuts]]
group    = "sys"
label    = "Reboot"
base     = "systemctl reboot"
mode     = "shell"
run_mode = "spawn"
confirm  = true

[[shortcuts]]
group    = "sys"
label    = "Logout"
base     = "loginctl terminate-user $USER"
mode     = "shell"
run_mode = "spawn"
confirm  = true

# Volume: stay_open lets you press Enter again for another step.
# These use wpctl, which comes with PipeWire's WirePlumber.
[[shortcuts]]
group     = "vol"
label     = "Volume up"
base      = "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"
mode      = "shell"
run_mode  = "spawn"
stay_open = true

[[shortcuts]]
group     = "vol"
label     = "Volume down"
base      = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"
mode      = "shell"
run_mode  = "spawn"
stay_open = true

[[shortcuts]]
group     = "vol"
label     = "Mute or unmute"
base      = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"
mode      = "shell"
run_mode  = "spawn"

# Folders: add your own projects here.
[[shortcuts]]
group = "dir"
label = "Home folder"
base  = "~"
mode  = "file"

[[shortcuts]]
group = "dir"
label = "Downloads"
base  = "~/Downloads"
mode  = "file"

[[shortcuts]]
group = "dir"
label = "Documents"
base  = "~/Documents"
mode  = "file"

# ── Groups that take text ───────────────────────────────────────────────
# With query_mode = "pass", the text goes to the shortcuts as {query} instead of
# narrowing the menu: `:web nim lang` offers that search on each site. Only
# these groups need a [[groups]] block.

[[groups]]
name       = "web"
query_mode = "pass"

[[shortcuts]]
group = "web"
label = "DuckDuckGo: "
base  = "https://duckduckgo.com/?q={query}"

[[shortcuts]]
group = "web"
label = "GitHub: "
base  = "https://github.com/search?q={query}"

[[shortcuts]]
group = "web"
label = "Reddit: "
base  = "https://www.reddit.com/search/?q={query}"

[[shortcuts]]
group = "web"
label = "OpenStreetMap: "
base  = "https://www.openstreetmap.org/search?query={query}"

# ── Scripts ─────────────────────────────────────────────────────────────
# Scripts can show their own menus with `nimlaunch --dmenu`. Ready-made ones for
# Wi-Fi, Bluetooth, clipboard history, a calculator and more:
# https://github.com/Vyrnexis/NimLaunch/tree/main/examples
# Save one in ~/.config/nimlaunch/scripts and remove the # signs:
#
# [[shortcuts]]
# prefix   = "wifi"
# label    = "Wi-Fi networks"
# base     = "bash ~/.config/nimlaunch/scripts/nimlaunch_wifi.sh"
# mode     = "shell"
# run_mode = "spawn"

# ── Themes ──────────────────────────────────────────────────────────────
# 20 themes are built in. Pick one with `:t`; the choice is remembered.
# To add your own, remove the # signs. Using the name of a built-in theme
# replaces that theme.
#
# [[themes]]
# name                = "My Theme"
# bgColorHex          = "#111111"   # window background
# fgColorHex          = "#f0f0f0"   # text
# highlightBgColorHex = "#2a2a2a"   # selected row
# highlightFgColorHex = "#ffffff"   # text in the selected row
# borderColorHex      = "#555555"
# matchFgColorHex     = "#ff8c42"   # matched letters
"""
