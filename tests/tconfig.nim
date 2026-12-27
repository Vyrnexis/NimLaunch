import std/[unittest, os, strutils, tables, sets, sequtils, options]
import parsetoml as toml
import ../src/[state, settings, actions, paths, themes, utils]

const LegacyThemeBlocks = """
[[themes]]
name                = "Default"
bgColorHex          = "#2E3440"
fgColorHex          = "#D8DEE9"
highlightBgColorHex = "#88C0D0"
highlightFgColorHex = "#2E3440"
borderColorHex      = "#8BE9FD"
matchFgColorHex     = "#f8c291"

[[themes]]
name                = "Ayu Dark"
bgColorHex          = "#0F1419"
fgColorHex          = "#BFBDB6"
highlightBgColorHex = "#59C2FF"
highlightFgColorHex = "#0F1419"
borderColorHex      = "#1F2328"
matchFgColorHex     = ""

[[themes]]
name                = "Ayu Light"
bgColorHex          = "#FAFAFA"
fgColorHex          = "#5C6773"
highlightBgColorHex = "#399EE6"
highlightFgColorHex = "#FAFAFA"
borderColorHex      = "#F0F0F0"
matchFgColorHex     = ""

[[themes]]
name                = "Catppuccin Frappe"
bgColorHex          = "#303446"
fgColorHex          = "#C6D0F5"
highlightBgColorHex = "#8CAAEE"
highlightFgColorHex = "#303446"
borderColorHex      = "#414559"
matchFgColorHex     = ""

[[themes]]
name                = "Catppuccin Latte"
bgColorHex          = "#EFF1F5"
fgColorHex          = "#4C4F69"
highlightBgColorHex = "#1E66F5"
highlightFgColorHex = "#EFF1F5"
borderColorHex      = "#BCC0CC"
matchFgColorHex     = ""

[[themes]]
name                = "Catppuccin Macchiato"
bgColorHex          = "#24273A"
fgColorHex          = "#CAD3F5"
highlightBgColorHex = "#8AADF4"
highlightFgColorHex = "#24273A"
borderColorHex      = "#363A4F"
matchFgColorHex     = ""

[[themes]]
name                = "Catppuccin Mocha"
bgColorHex          = "#1E1E2E"
fgColorHex          = "#CDD6F4"
highlightBgColorHex = "#89B4FA"
highlightFgColorHex = "#1E1E2E"
borderColorHex      = "#313244"
matchFgColorHex     = ""

[[themes]]
name                = "Dracula"
bgColorHex          = "#282A36"
fgColorHex          = "#F8F8F2"
highlightBgColorHex = "#BD93F9"
highlightFgColorHex = "#282A36"
borderColorHex      = "#44475A"
matchFgColorHex     = ""

[[themes]]
name                = "GitHub Dark"
bgColorHex          = "#0D1117"
fgColorHex          = "#E6EDF3"
highlightBgColorHex = "#388BFD"
highlightFgColorHex = "#0D1117"
borderColorHex      = "#30363D"
matchFgColorHex     = ""

[[themes]]
name                = "GitHub Light"
bgColorHex          = "#FFFFFF"
fgColorHex          = "#1F2328"
highlightBgColorHex = "#0969DA"
highlightFgColorHex = "#FFFFFF"
borderColorHex      = "#D1D9E0"
matchFgColorHex     = ""

[[themes]]
name                = "Gruvbox Dark"
bgColorHex          = "#282828"
fgColorHex          = "#EBDBB2"
highlightBgColorHex = "#83A598"
highlightFgColorHex = "#282828"
borderColorHex      = "#3C3836"
matchFgColorHex     = ""

[[themes]]
name                = "Gruvbox Light"
bgColorHex          = "#FBF1C7"
fgColorHex          = "#3C3836"
highlightBgColorHex = "#83A598"
highlightFgColorHex = "#FBF1C7"
borderColorHex      = "#EBDBB2"
matchFgColorHex     = ""

[[themes]]
name                = "Nord"
bgColorHex          = "#2E3440"
fgColorHex          = "#D8DEE9"
highlightBgColorHex = "#88C0D0"
highlightFgColorHex = "#2E3440"
borderColorHex      = "#4C566A"
matchFgColorHex     = ""
"""
  ## The 13 [[themes]] blocks that older generated configs contained.

proc themeIndex(name: string): int =
  result = -1
  for i, th in ctx.themeList:
    if th.name.toLowerAscii == name.toLowerAscii:
      return i

proc loadConfigText(toml: string; savedTheme = "") =
  ## Load *toml* with the saved-theme cache isolated from the real one;
  ## *savedTheme* simulates a theme previously picked with `:t`.
  let cfgPath = getTempDir() / "nimlaunch_test_themes.toml"
  let cacheHome = getTempDir() / "nimlaunch-test-theme-cache"
  let hadCacheHome = existsEnv("XDG_CACHE_HOME")
  let oldCacheHome = getEnv("XDG_CACHE_HOME")
  putEnv("XDG_CACHE_HOME", cacheHome)
  let hadStateHome = existsEnv("XDG_STATE_HOME")
  let oldStateHome = getEnv("XDG_STATE_HOME")
  putEnv("XDG_STATE_HOME", cacheHome / "state")
  defer:
    if hadStateHome: putEnv("XDG_STATE_HOME", oldStateHome)
    else: delEnv("XDG_STATE_HOME")
    if hadCacheHome: putEnv("XDG_CACHE_HOME", oldCacheHome)
    else: delEnv("XDG_CACHE_HOME")
    if fileExists(cfgPath): removeFile(cfgPath)
    if dirExists(cacheHome): removeDir(cacheHome)
  writeFile(cfgPath, toml)
  if savedTheme.len > 0:
    createDir(cacheHome / "nimlaunch")
    writeFile(cacheHome / "nimlaunch" / "theme", savedTheme & "\n")
  ctx.configOverridePath = cfgPath
  initLauncherConfig()

suite "Configuration and Shortcuts tests":
  test "load shortcuts from TOML table":
    let examplePath = currentSourcePath().parentDir.parentDir / "examples" / "nimlaunch.toml"
    check fileExists(examplePath)

    ctx.configOverridePath = examplePath
    initLauncherConfig()
    check ctx.shortcuts.len > 0

    var foundGoogle = false
    var foundSvcStatus = false
    for sc in ctx.shortcuts:
      if sc.prefix == "g":
        foundGoogle = true
        check sc.mode == smUrl
        check sc.base.contains("google.com")
      elif sc.group == "svc" and sc.base.contains("systemctl status"):
        foundSvcStatus = true
        check sc.mode == smShell
    check foundGoogle
    check foundSvcStatus
    check nameConflicts().len == 0
    ## Every example script has a shortcut.
    for script in walkFiles(examplePath.parentDir / "scripts" / "*.sh"):
      check ctx.shortcuts.anyIt(script.extractFilename in it.base)

  test "parseCommand routing":
    let web = parseCommand(":g nim language")
    check web.kind == ckShortcut
    check web.rest == "nim language"
    check web.shortcutIndex >= 0
    check ctx.shortcuts[web.shortcutIndex].prefix == "g"

    let svc = parseCommand(":svc ssh")
    check svc.kind == ckGroup
    check svc.group == "svc"
    check svc.rest == "ssh"

    check parseCommand(":s myfile.nim") ==
        ParsedCommand(kind: ckSearch, rest: "myfile.nim")
    for run in ["!ls -la", "! ls -la ", ":r ls -la"]:
      check parseCommand(run) == ParsedCommand(kind: ckRun, rest: "ls -la")
    check parseCommand("!") == ParsedCommand(kind: ckRun)
    check parseCommand(":") == ParsedCommand(kind: ckCommands)
    check parseCommand(":Nope x") ==
        ParsedCommand(kind: ckCommands, rest: "nope x")
    check parseCommand("firefox") ==
        ParsedCommand(kind: ckNone, rest: "firefox")

  test "group query modes":
    check ctx.groupQueryModes.hasKey("sys")
    check ctx.groupQueryModes["sys"] == gqmFilter

    check ctx.groupQueryModes.hasKey("svc")
    check ctx.groupQueryModes["svc"] == gqmPass

  test "built-in themes are complete and unique":
    check BuiltinThemes.len == 20
    check BuiltinThemes[0].name == "Default"
    var seen = initHashSet[string]()
    for th in BuiltinThemes:
      check th.name.len > 0
      check not seen.containsOrIncl(th.name.toLowerAscii)
    for want in ["Default", "Nord", "Synthwave 84"]:
      check want.toLowerAscii in seen

  test "removed themes are all in examples/themes-extra.toml":
    let tbl = toml.parseFile(currentSourcePath().parentDir().parentDir() /
        "examples" / "themes-extra.toml")
    let blocks = tbl["themes"].getElems()
    check blocks.len == 64
    var seen = initHashSet[string]()
    for th in BuiltinThemes:
      seen.incl th.name.toLowerAscii
    for blk in blocks:
      let entry = blk.getTable()
      check not seen.containsOrIncl(entry["name"].getStr().toLowerAscii)
      for key in ["bgColorHex", "fgColorHex", "highlightBgColorHex",
          "highlightFgColorHex", "borderColorHex"]:
        check parseHexRgb8(entry[key].getStr()).isSome
      let match = entry["matchFgColorHex"].getStr()
      check match.len == 0 or parseHexRgb8(match).isSome

  test "config without themes loads built-ins and picks Default":
    loadConfigText("[window]\nwidth = 500\n")
    check ctx.themeList.len == BuiltinThemes.len
    check ctx.config.themeName == "Default"
    check ctx.config.bgColorHex == BuiltinThemes[0].bgColorHex

  test "default config contains no active theme blocks":
    check not defaultToml.contains("\n[[themes]]")
    loadConfigText(defaultToml)
    check ctx.shortcuts.filterIt(it.confirm).mapIt(it.label) ==
        @["Shutdown", "Reboot", "Logout"]
    check nameConflicts().len == 0
    ## Every example in the file is loaded, and only `web` passes text on.
    check ctx.shortcuts.len == defaultToml.count("\n[[shortcuts]]")
    for name, mode in ctx.groupQueryModes:
      check (mode == gqmPass) == (name == "web")
    check ctx.themeList.len == BuiltinThemes.len
    check ctx.config.themeName == "Default"

  test "user theme overrides a built-in without duplicating it":
    loadConfigText("""
[[themes]]
name = "nord"
bgColorHex = "#010203"
fgColorHex = "#040506"
highlightBgColorHex = "#070809"
highlightFgColorHex = "#0a0b0c"
borderColorHex = "#0d0e0f"
matchFgColorHex = ""
""", savedTheme = "Nord")
    check ctx.themeList.len == BuiltinThemes.len
    let idx = themeIndex("Nord")
    check idx == themeIndex("nord")
    check ctx.themeList[idx].name == "nord"
    check ctx.themeList[idx].bgColorHex == "#010203"
    check ctx.config.bgColorHex == "#010203"
    var count = 0
    for th in ctx.themeList:
      if th.name.toLowerAscii == "nord": inc count
    check count == 1

  test "new user theme is appended and can be chosen":
    loadConfigText("""
[[themes]]
name = "My Theme"
bgColorHex = "#111111"
fgColorHex = "#f0f0f0"
highlightBgColorHex = "#2a2a2a"
highlightFgColorHex = "#ffffff"
borderColorHex = "#555555"
matchFgColorHex = "#ff8c42"
""", savedTheme = "My Theme")
    check ctx.themeList.len == BuiltinThemes.len + 1
    check ctx.themeList[^1].name == "My Theme"
    check ctx.config.themeName == "My Theme"
    check ctx.config.matchFgColorHex == "#ff8c42"

  test "user theme without a name is skipped":
    loadConfigText("""
[[themes]]
bgColorHex = "#111111"

[[themes]]
name = "  "
bgColorHex = "#222222"
""")
    check ctx.themeList.len == BuiltinThemes.len

  test "legacy default config with 13 theme blocks has no duplicates":
    loadConfigText("[window]\nwidth = 500\n\n" & LegacyThemeBlocks &
        "\n[theme]\nlast_chosen = \"Gruvbox Dark\"\n", savedTheme = "Gruvbox Dark")
    ## Three of them (Ayu Light, Catppuccin Frappe and Macchiato) are no
    ## longer built in, so they are added.
    check ctx.themeList.len == BuiltinThemes.len + 3
    check ctx.config.themeName == "Gruvbox Dark"
    var seen = initHashSet[string]()
    for th in ctx.themeList:
      check not seen.containsOrIncl(th.name.toLowerAscii)

  test "unknown saved theme falls back to the first theme":
    loadConfigText("", savedTheme = "No Such Theme")
    check ctx.config.themeName == ctx.themeList[0].name

  test "loading a config without the saved theme keeps the theme file":
    let root = getTempDir() / "nimlaunch-test-theme-keep"
    let cfgPath = root / "other.toml"
    let hadCacheHome = existsEnv("XDG_CACHE_HOME")
    let oldCacheHome = getEnv("XDG_CACHE_HOME")
    let hadStateHome = existsEnv("XDG_STATE_HOME")
    let oldStateHome = getEnv("XDG_STATE_HOME")
    defer:
      if hadCacheHome: putEnv("XDG_CACHE_HOME", oldCacheHome)
      else: delEnv("XDG_CACHE_HOME")
      if hadStateHome: putEnv("XDG_STATE_HOME", oldStateHome)
      else: delEnv("XDG_STATE_HOME")
      removeDir(root)
    putEnv("XDG_CACHE_HOME", root)
    putEnv("XDG_STATE_HOME", root / "state")
    createDir(root / "nimlaunch")
    writeFile(root / "nimlaunch" / "theme", "Mine\n")
    writeFile(cfgPath, "")
    ctx.configOverridePath = cfgPath
    initLauncherConfig()
    check ctx.config.themeName == ctx.themeList[0].name
    check readFile(root / "nimlaunch" / "theme") == "Mine\n"
    check not fileExists(root / "state" / "nimlaunch" / "theme")

  test "the theme file in the state dir wins over the old cached one":
    let root = getTempDir() / "nimlaunch-test-theme-state"
    let cfgPath = root / "config.toml"
    let hadCacheHome = existsEnv("XDG_CACHE_HOME")
    let oldCacheHome = getEnv("XDG_CACHE_HOME")
    let hadStateHome = existsEnv("XDG_STATE_HOME")
    let oldStateHome = getEnv("XDG_STATE_HOME")
    defer:
      if hadCacheHome: putEnv("XDG_CACHE_HOME", oldCacheHome)
      else: delEnv("XDG_CACHE_HOME")
      if hadStateHome: putEnv("XDG_STATE_HOME", oldStateHome)
      else: delEnv("XDG_STATE_HOME")
      removeDir(root)
    removeDir(root)
    putEnv("XDG_CACHE_HOME", root / "cache")
    putEnv("XDG_STATE_HOME", root / "state")
    createDir(cacheDir())
    writeFile(cacheDir() / "theme", BuiltinThemes[1].name & "\n")
    writeFile(cfgPath, "")
    ctx.configOverridePath = cfgPath
    initLauncherConfig()
    check ctx.config.themeName == BuiltinThemes[1].name
    ctx.config.themeName = BuiltinThemes[2].name
    check saveLastTheme()
    check readFile(cacheDir() / "theme") == BuiltinThemes[1].name & "\n"
    initLauncherConfig()
    check ctx.config.themeName == BuiltinThemes[2].name
    check toSeq(walkDir(stateDir(), relative = true)).mapIt(it.path) == @["theme"]

  test "shortcut base keeps a trailing space only":
    loadConfigText("""
[[shortcuts]]
prefix = "a"
base = "  echo "
[[shortcuts]]
prefix = "b"
base = "echo\t\n"
[[shortcuts]]
prefix = "c"
base = "   "
""")
    check ctx.shortcuts.mapIt(it.base) == @["echo ", "echo"]

  test "window app_id and video_driver load; invalid drivers are ignored":
    loadConfigText("")
    check ctx.config.appId == ""
    check ctx.config.videoDriver == ""
    loadConfigText("[window]\napp_id = \"menu\"\nvideo_driver = \"X11\"\n")
    check ctx.config.appId == "menu"
    check ctx.config.videoDriver == "x11"
    check not ctx.config.layerShell
    loadConfigText("[window]\nlayer_shell = true\n")
    check ctx.config.layerShell
    loadConfigText("[window]\nvideo_driver = \"kmsdrm\"\n")
    check ctx.config.videoDriver == ""

  test "obsolete [theme] last_chosen is ignored":
    loadConfigText("[theme]\nlast_chosen = \"Nord\"\n")
    check ctx.config.themeName == "Default"

  test "window line_height and show_clock load, clamp and default":
    loadConfigText("")
    check ctx.config.lineHeight == 22
    check ctx.config.showClock
    check ctx.config.terminalExe == ""
    loadConfigText("[window]\nline_height = 40\nshow_clock = false\n")
    check ctx.config.lineHeight == 40
    check not ctx.config.showClock
    loadConfigText("[window]\nline_height = 1\n")
    check ctx.config.lineHeight == 12
    loadConfigText("[window]\nline_height = 9999\n")
    check ctx.config.lineHeight == 200

  test "nameConflicts reports shadowed groups and prefixes":
    loadConfigText("""
[[groups]]
name = "s"
[[groups]]
name = "web"
[[shortcuts]]
prefix = ":r"
base = "x"
[[shortcuts]]
prefix = ":web"
base = "y"
[[shortcuts]]
prefix = ":ok"
base = "z"
""")
    let found = nameConflicts()
    check found.len == 3
    check found.anyIt("group \"s\"" in it)
    check found.anyIt("prefix \"r\"" in it)
    check found.anyIt("prefix \"web\"" in it)

  test "ignore the removed pollIntervalMs setting":
    let cfgPath = getTempDir() / "nimlaunch_test_legacy_poll.toml"
    defer:
      if fileExists(cfgPath): removeFile(cfgPath)
    writeFile(cfgPath, defaultToml.replace("width = 500",
        "pollIntervalMs = 50\nwidth = 777"))
    ctx.configOverridePath = cfgPath
    initLauncherConfig()
    check ctx.config.winWidth == 777

  test "respect XDG data and root config paths":
    let hadDataHome = existsEnv("XDG_DATA_HOME")
    let oldDataHome = getEnv("XDG_DATA_HOME")
    let hadConfigHome = existsEnv("XDG_CONFIG_HOME")
    let oldConfigHome = getEnv("XDG_CONFIG_HOME")
    defer:
      if hadDataHome: putEnv("XDG_DATA_HOME", oldDataHome)
      else: delEnv("XDG_DATA_HOME")
      if hadConfigHome: putEnv("XDG_CONFIG_HOME", oldConfigHome)
      else: delEnv("XDG_CONFIG_HOME")
    let customData = getTempDir() / "nimlaunch-xdg-data"
    putEnv("XDG_DATA_HOME", customData & DirSep)
    putEnv("XDG_CONFIG_HOME", $DirSep)
    let dirs = applicationDirs()
    check dirs[0] == customData / "applications"
    check userConfigHome() == $DirSep
    check configDir() == $DirSep / "nimlaunch"

  test "defaultToml values equal the in-code defaults":
    let tbl = toml.parseString(defaultToml)
    let d = Config()
    let win = tbl["window"].getTable()
    check win["width"].getInt() == d.winWidth
    check win["line_height"].getInt() == d.lineHeight
    check win["show_clock"].getBool() == d.showClock
    check win["opacity"].getFloat() == d.opacity
    check win["max_visible_items"].getInt() == d.maxVisibleItems
    check win["center"].getBool() == d.centerWindow
    check win["position_x"].getInt() == d.positionX
    check win["position_y"].getInt() == d.positionY
    check win["vertical_align"].getStr() == d.verticalAlign
    check win["display"].getInt() == d.displayIndex
    check win["app_id"].getStr() == d.appId
    check win["video_driver"].getStr() == d.videoDriver
    check win["layer_shell"].getBool() == d.layerShell
    check tbl["font"]["fontname"].getStr() == d.fontName
    let inp = tbl["input"].getTable()
    check inp["prompt"].getStr() == d.prompt
    check inp["cursor"].getStr() == d.cursor
    check inp["vim_mode"].getBool() == d.vimMode
    check tbl["terminal"]["program"].getStr() == d.terminalExe
    check tbl["border"]["width"].getInt() == d.borderWidth
    check tbl["icons"]["enabled"].getBool() == d.showIcons

  test "broken config keeps defaults and the default sys group":
    let cfgPath = getTempDir() / "nimlaunch_test_broken.toml"
    defer:
      if fileExists(cfgPath): removeFile(cfgPath)
    writeFile(cfgPath, "[window\nwidth = 777\n")
    ctx.configOverridePath = cfgPath
    initLauncherConfig()
    check ctx.config.winWidth == Config().winWidth
    check ctx.groupQueryModes.hasKey("sys")
    check ctx.shortcuts.len > 0
    ## `:config` opens the broken file, to fix it.
    check ctx.shortcuts.filterIt(it.prefix == "config")[0].base == cfgPath

  test "a new config points :config at itself":
    let cfgPath = getTempDir() / "nimlaunch_test_new \"x\".toml"
    removeFile(cfgPath)
    defer: removeFile(cfgPath)
    ctx.configOverridePath = cfgPath
    initLauncherConfig()
    check fileExists(cfgPath)
    check ctx.shortcuts.filterIt(it.prefix == "config")[0].base == cfgPath
