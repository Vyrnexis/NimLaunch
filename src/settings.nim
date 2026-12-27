## settings.nim — config and theme loading for NimLaunch.

import std/[os, strutils, math, options, tables, syncio, algorithm, sequtils]
import parsetoml as toml
import ./[state as st, gui, utils, paths, themes]

var
  baseMatchFgColorHex = "" ## default fallback for match highlight colour

proc applyTheme*(cfg: var Config; name: string) =
  ## Set theme fields from `ctx.themeList` by name; respect explicit match color.
  let fallbackMatch = if baseMatchFgColorHex.len > 0:
    baseMatchFgColorHex
  else:
    cfg.matchFgColorHex
  for i, th in ctx.themeList:
    if th.name.toLowerAscii == name.toLowerAscii:
      cfg.bgColorHex = th.bgColorHex
      cfg.fgColorHex = th.fgColorHex
      cfg.highlightBgColorHex = th.highlightBgColorHex
      cfg.highlightFgColorHex = th.highlightFgColorHex
      cfg.borderColorHex = th.borderColorHex
      if th.matchFgColorHex.len > 0:
        cfg.matchFgColorHex = th.matchFgColorHex
      else:
        cfg.matchFgColorHex = fallbackMatch
      cfg.themeName = th.name
      break

proc getRgb(hex: string; defaultRgb: Rgb): Rgb =
  let opt = parseHexRgb8(hex)
  if isSome(opt): get(opt) else: defaultRgb

proc updateParsedColors*(cfg: var Config) =
  ## Resolve hex → RGB colours for SDL rendering. Fallback if invalid.
  cfg.bgColor = getRgb(cfg.bgColorHex, Rgb(r: 30, g: 30, b: 30))
  cfg.fgColor = getRgb(cfg.fgColorHex, Rgb(r: 200, g: 200, b: 200))
  cfg.highlightBgColor = getRgb(cfg.highlightBgColorHex, Rgb(r: 60, g: 60, b: 60))
  cfg.highlightFgColor = getRgb(cfg.highlightFgColorHex, Rgb(r: 255, g: 255, b: 255))
  cfg.borderColor = getRgb(cfg.borderColorHex, Rgb(r: 100, g: 100, b: 100))
  cfg.matchFgColor = getRgb(cfg.matchFgColorHex, Rgb(r: 255, g: 100, b: 100))

proc applyThemeAndColors*(cfg: var Config; name: string; doNotify = true;
    doRedraw = true) =
  ## Apply theme, resolve colors, push to GUI, and optionally redraw.
  applyTheme(cfg, name)
  updateParsedColors(cfg)
  gui.updateGuiColors()
  if doNotify:
    gui.notifyThemeChanged(name)
  if doRedraw:
    gui.redrawWindow()

## Persist the selected theme separately from user-authored configuration.
proc saveLastTheme*(): bool =
  let path = stateDir() / "theme"
  try:
    writeFileAtomic(path, ctx.config.themeName & "\n")
    true
  except IOError, OSError:
    let e = getCurrentException()
    stderr.writeLine "saveLastTheme warning: unable to write " & path &
        " (" & $e.name & "): " & e.msg
    false

template withSection(tbl: toml.TomlValueRef; name, cfgPath: string; body: untyped) =
  ## Run `body` with the `[name]` table injected as `sec`; warn if it is malformed.
  if tbl.hasKey(name):
    try:
      let sec {.inject.} = tbl[name].getTable()
      body
    except CatchableError:
      stderr.writeLine "NimLaunch warning: ignoring invalid [" & name &
          "] section in " & cfgPath

template forEachEntry(tbl: toml.TomlValueRef; name, cfgPath: string; entry,
    body: untyped) =
  ## Run `body` for each `[[name]]` entry (bound to `entry`); count and warn on bad ones.
  if tbl.hasKey(name):
    try:
      var invalidCount = 0
      for entry in tbl[name].getElems():
        try:
          body
        except CatchableError:
          inc invalidCount
      if invalidCount > 0:
        stderr.writeLine "NimLaunch warning: skipped " & $invalidCount &
            " invalid [[" & name & "]] entries in " & cfgPath
    except CatchableError:
      stderr.writeLine "NimLaunch warning: ignoring invalid [[" & name &
          "]] entries in " & cfgPath

proc loadShortcutsSection(tbl: toml.TomlValueRef; cfgPath: string) =
  ## Populate `ctx.shortcuts` from `[[shortcuts]]` entries in *tbl*.
  ctx.shortcuts = @[]
  forEachEntry(tbl, "shortcuts", cfgPath, scVal):
    let scTbl = scVal.getTable()
    let prefixRaw = scTbl.getOrDefault("prefix").getStr("")
    var prefix = normalizePrefix(prefixRaw)
    ## A trailing space is meaningful: it separates `base` from an appended query.
    let base = scTbl.getOrDefault("base").getStr("").strip(trailing = false)
        .strip(leading = false, chars = {'\t', '\r', '\n'})
    let label = scTbl.getOrDefault("label").getStr("").strip(chars = {'\t',
        '\r', '\n'})
    let modeStr = scTbl.getOrDefault("mode").getStr("url").toLowerAscii
    let group = scTbl.getOrDefault("group").getStr("").strip().toLowerAscii
    let runModeStr = scTbl.getOrDefault("run_mode").getStr("").strip().toLowerAscii
    let stayOpen = scTbl.getOrDefault("stay_open").getBool(false)
    let confirm = scTbl.getOrDefault("confirm").getBool(false)

    if base.strip().len == 0:
      continue
    if group.len > 0:
      prefix.setLen(0)
    if prefix.len == 0 and group.len == 0:
      continue

    var mode = smUrl
    case modeStr
    of "shell": mode = smShell
    of "file": mode = smFile
    else: discard

    var runMode = pamTerminal
    case runModeStr
    of "spawn": runMode = pamSpawn
    of "terminal": runMode = pamTerminal
    else: discard

    ctx.shortcuts.add Shortcut(prefix: prefix,
                              label: label,
                              base: base,
                              mode: mode,
                              group: group,
                              runMode: runMode,
                              stayOpen: stayOpen,
                              confirm: confirm)

proc parseGroupQueryMode(modeStr: string): GroupQueryMode =
  case modeStr
  of "pass", "passthrough", "pass-through": gqmPass
  else: gqmFilter

proc loadGroupsSection(tbl: toml.TomlValueRef; cfgPath: string) =
  ## Populate `ctx.groupQueryModes` from `[[groups]]` entries in *tbl*.
  ctx.groupQueryModes = initTable[string, GroupQueryMode]()
  forEachEntry(tbl, "groups", cfgPath, grpVal):
    let grpTbl = grpVal.getTable()
    let name = grpTbl.getOrDefault("name").getStr("").strip().toLowerAscii
    if name.len == 0:
      continue
    let modeStr = grpTbl.getOrDefault("query_mode").getStr("filter").strip().toLowerAscii
    ctx.groupQueryModes[name] = parseGroupQueryMode(modeStr)

proc ensureGroupDefaults() =
  ## Ensure every shortcut group exists with a default query mode.
  for sc in ctx.shortcuts:
    if sc.group.len == 0: continue
    if not ctx.groupQueryModes.hasKey(sc.group):
      ctx.groupQueryModes[sc.group] = gqmFilter

const BuiltinKeywords = BuiltinCommands.mapIt(it[0])

proc nameConflicts*(): seq[string] =
  ## Describe groups and shortcut prefixes that a built-in command or a
  ## shortcut shadows, since parseCommand never reaches them.
  var groups: seq[string] = @[]
  for name in ctx.groupQueryModes.keys:
    groups.add name
  groups.sort()
  for name in groups:
    if name in BuiltinKeywords:
      result.add "group \"" & name & "\" is shadowed by the built-in :" & name & " command"
  for sc in ctx.shortcuts:
    if sc.prefix.len == 0: continue
    if sc.prefix in BuiltinKeywords:
      result.add "shortcut prefix \"" & sc.prefix &
          "\" is shadowed by the built-in :" & sc.prefix & " command"
    elif ctx.groupQueryModes.hasKey(sc.prefix):
      result.add "shortcut prefix \"" & sc.prefix & "\" shadows the group of the same name"

proc starterConfig(cfgPath: string): string =
  ## The default config for `cfgPath`: its `:config` shortcut opens that file,
  ## also with `--config` or a custom XDG_CONFIG_HOME.
  const StandardPath = "~/.config/nimlaunch/nimlaunch.toml"
  let path = absolutePath(cfgPath)
  if path == expandTilde(StandardPath): defaultToml
  else: defaultToml.replace("\"" & StandardPath & "\"",
      "\"" & path.multiReplace(("\\", "\\\\"), ("\"", "\\\"")) & "\"")

proc initLauncherConfig*() =
  ## Initialize defaults, read TOML, apply last theme, compute geometry.
  ctx.config = Config()
  ctx.groupQueryModes = initTable[string, GroupQueryMode]()

  ## Ensure TOML exists
  let cfgDir = configDir()
  let cfgPath = if ctx.configOverridePath.len > 0: ctx.configOverridePath else: cfgDir / "nimlaunch.toml"
  if not fileExists(cfgPath):
    try:
      createDir(parentDir(cfgPath))
      writeFile(cfgPath, starterConfig(cfgPath))
      stderr.writeLine "Created default config at " & cfgPath
    except CatchableError as e:
      stderr.writeLine "NimLaunch warning: unable to write default config at " &
          cfgPath & " (" & $e.name & "): " & e.msg

  ## Parse TOML
  var tbl: toml.TomlValueRef
  var configValid = true
  try:
    tbl = toml.parseFile(cfgPath)
  except CatchableError as e:
    configValid = false
    stderr.writeLine "NimLaunch config error: failed to parse " & cfgPath
    stderr.writeLine "  " & $e.name & ": " & e.msg
    stderr.writeLine "  NimLaunch is ignoring this file and using built-in defaults for this session."
    stderr.writeLine "  Fix the TOML file and restart NimLaunch to restore your saved settings."
    tbl = toml.newTTable()

  ## window
  withSection(tbl, "window", cfgPath):
    ctx.config.winWidth = sec.getOrDefault("width").getInt(ctx.config.winWidth)
    ctx.config.lineHeight = sec.getOrDefault("line_height").getInt(
        ctx.config.lineHeight)
    ctx.config.showClock = sec.getOrDefault("show_clock").getBool(
        ctx.config.showClock)
    ctx.config.maxVisibleItems = sec.getOrDefault("max_visible_items").getInt(
        ctx.config.maxVisibleItems)
    ctx.config.centerWindow = sec.getOrDefault("center").getBool(
        ctx.config.centerWindow)
    ctx.config.positionX = sec.getOrDefault("position_x").getInt(
        ctx.config.positionX)
    ctx.config.positionY = sec.getOrDefault("position_y").getInt(
        ctx.config.positionY)
    ctx.config.verticalAlign = sec.getOrDefault("vertical_align").getStr(
        ctx.config.verticalAlign)
    ctx.config.displayIndex = sec.getOrDefault("display").getInt(
        ctx.config.displayIndex)
    ctx.config.opacity = sec.getOrDefault("opacity").getFloat(ctx.config.opacity)
    ctx.config.appId = sec.getOrDefault("app_id").getStr(ctx.config.appId)
    ctx.config.layerShell = sec.getOrDefault("layer_shell").getBool(
        ctx.config.layerShell)
    let driver = sec.getOrDefault("video_driver").getStr("").strip().toLowerAscii
    if driver in ["", "x11", "wayland"]:
      ctx.config.videoDriver = driver
    else:
      stderr.writeLine "NimLaunch warning: ignoring invalid [window] video_driver \"" &
          driver & "\" in " & cfgPath

  ## font
  withSection(tbl, "font", cfgPath):
    ctx.config.fontName = sec.getOrDefault("fontname").getStr(ctx.config.fontName)

  ## input
  withSection(tbl, "input", cfgPath):
    ctx.config.prompt = sec.getOrDefault("prompt").getStr(ctx.config.prompt)
    ctx.config.cursor = sec.getOrDefault("cursor").getStr(ctx.config.cursor)
    ctx.config.vimMode = sec.getOrDefault("vim_mode").getBool(ctx.config.vimMode)

  ## terminal
  withSection(tbl, "terminal", cfgPath):
    ctx.config.terminalExe = sec.getOrDefault("program").getStr(
        ctx.config.terminalExe)

  ## border
  withSection(tbl, "border", cfgPath):
    ctx.config.borderWidth = sec.getOrDefault("width").getInt(
        ctx.config.borderWidth)

  ## icons
  withSection(tbl, "icons", cfgPath):
    ctx.config.showIcons = sec.getOrDefault("enabled").getBool(
        ctx.config.showIcons)

  ## themes: built-ins first; a user [[themes]] entry replaces a built-in of the
  ## same name (case-insensitive) in place, otherwise it is appended.
  ctx.themeList = BuiltinThemes
  forEachEntry(tbl, "themes", cfgPath, thVal):
    let th = thVal.getTable()
    let userTheme = Theme(
      name: th.getOrDefault("name").getStr("").strip(),
      bgColorHex: th.getOrDefault("bgColorHex").getStr(""),
      fgColorHex: th.getOrDefault("fgColorHex").getStr(""),
      highlightBgColorHex: th.getOrDefault("highlightBgColorHex").getStr(""),
      highlightFgColorHex: th.getOrDefault("highlightFgColorHex").getStr(""),
      borderColorHex: th.getOrDefault("borderColorHex").getStr(""),
      matchFgColorHex: th.getOrDefault("matchFgColorHex").getStr("")
    )
    if userTheme.name.len == 0:
      raise newException(ValueError, "theme without a name")
    var replaced = false
    for i, known in ctx.themeList:
      if not replaced and known.name.toLowerAscii == userTheme.name.toLowerAscii:
        ctx.themeList[i] = userTheme
        replaced = true
    if not replaced:
      ctx.themeList.add userTheme

  ## A broken config keeps the in-code settings and built-in themes; only the
  ## default shortcuts and groups come from `defaultToml`.
  let listsTbl = if configValid: tbl else: toml.parseString(starterConfig(cfgPath))
  loadGroupsSection(listsTbl, cfgPath)
  loadShortcutsSection(listsTbl, cfgPath)
  ensureGroupDefaults()
  for msg in nameConflicts():
    stderr.writeLine "NimLaunch warning: " & msg

  ## Active theme: the name saved by `:t` (case-insensitive), else the first theme.
  var lastName = ""
  let savedThemePath = stateReadPath("theme")
  if fileExists(savedThemePath):
    try:
      let savedName = readFile(savedThemePath).strip()
      if savedName.len > 0:
        lastName = savedName
    except IOError, OSError:
      let e = getCurrentException()
      stderr.writeLine "NimLaunch warning: unable to read " & savedThemePath &
          " (" & $e.name & "): " & e.msg
  var pickedIndex = -1
  if lastName.len > 0:
    for i, th in ctx.themeList:
      if th.name.toLowerAscii == lastName.toLowerAscii:
        pickedIndex = i
        break
  if pickedIndex < 0:
    pickedIndex = 0
    ## Most likely one of the themes that is no longer built in.
    if lastName.len > 0:
      stderr.writeLine "NimLaunch warning: saved theme \"" & lastName &
          "\" not found, using \"" & ctx.themeList[0].name &
          "\". Removed themes can be copied from examples/themes-extra.toml."

  let chosen = ctx.themeList[pickedIndex].name
  ctx.config.themeName = chosen
  if baseMatchFgColorHex.len == 0:
    baseMatchFgColorHex = ctx.config.matchFgColorHex
  ## Startup never writes the theme file: a config that lacks the saved theme
  ## (another `--config`) must not overwrite the user's choice.
  applyTheme(ctx.config, chosen)

  ## guard rails for ctx.config values that affect layout/search limits
  ctx.config.winWidth = clamp(ctx.config.winWidth, 200, 4000)
  ctx.config.maxVisibleItems = clamp(ctx.config.maxVisibleItems, 1, 100)
  ctx.config.lineHeight = clamp(ctx.config.lineHeight, 12, 200)
  if ctx.config.borderWidth < 0:
    ctx.config.borderWidth = 0
  elif ctx.config.borderWidth > 64:
    ctx.config.borderWidth = 64
  if ctx.config.displayIndex < 0:
    ctx.config.displayIndex = 0
  ctx.config.opacity = clamp(ctx.config.opacity, 0.1, 1.0)

