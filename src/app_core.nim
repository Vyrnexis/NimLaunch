## app_core.nim — building the visible list, selection, theme preview and launching.

import std/[os, syncio]
import ./[state, line_edit, parser, gui, settings, proc_utils, search, actions, usage]

# ── Theme preview session ──
proc beginThemePreviewSession*() =
  if not ctx.themePreviewActive:
    ctx.themePreviewActive = true
    ctx.themePreviewBaseTheme = ctx.config.themeName
    ctx.themePreviewCurrent = ctx.config.themeName

proc endThemePreviewSession*(persist: bool) =
  if not ctx.themePreviewActive:
    return
  if persist:
    ctx.themePreviewBaseTheme = ctx.config.themeName
    ctx.themePreviewCurrent = ctx.config.themeName
  else:
    if ctx.themePreviewBaseTheme.len > 0 and ctx.themePreviewCurrent.len > 0 and
       ctx.themePreviewCurrent != ctx.themePreviewBaseTheme:
      applyThemeAndColors(ctx.config, ctx.themePreviewBaseTheme, doRedraw = false)
      ctx.themePreviewCurrent = ctx.themePreviewBaseTheme
  ctx.themePreviewActive = false

proc updateThemePreview*(isThemeCmd: bool; selectedIndex: int) =
  if not isThemeCmd:
    return
  if ctx.actions.len == 0:
    endThemePreviewSession(false)
    return
  beginThemePreviewSession()
  if selectedIndex < 0 or selectedIndex >= ctx.actions.len:
    return
  let act = ctx.actions[selectedIndex]
  if act.kind != akTheme:
    return
  let name = act.exec
  if ctx.themePreviewCurrent == name:
    return
  applyThemeAndColors(ctx.config, name, doRedraw = false)
  ctx.themePreviewCurrent = name

proc updateDisplayState(cmd: CmdKind; defaultIndex: int) =
  ## Maintain selection and preview state after the actions changed.
  if ctx.actions.len == 0:
    if cmd == ckTheme:
      endThemePreviewSession(false)
    else:
      ctx.selectedIndex = 0
      ctx.viewOffset = 0
  else:
    let maxIndex = ctx.actions.len - 1
    let clamped = min(defaultIndex, maxIndex)
    ctx.selectedIndex = clamped
    let visible = gui.visibleRowCount()
    if clamped >= visible:
      ctx.viewOffset = clamped - visible + 1
    else:
      ctx.viewOffset = 0

    if cmd == ckTheme:
      if ctx.actions.len > 0 and ctx.actions[ctx.selectedIndex].kind == akTheme:
        updateThemePreview(cmd == ckTheme, ctx.selectedIndex)
      else:
        endThemePreviewSession(false)
    else:
      endThemePreviewSession(false)

# ── Build ctx.actions and display state ────────────────────────────────────────
proc buildActions*() =
  ## Populate actions (with their highlight spans) from the current input.
  if ctx.dmenuMode:
    ctx.actions = buildDmenuActions(ctx.input.text)
    updateDisplayState(ckNone, 0)
    return

  let parsed = parseCommand(ctx.input.text)
  let cmd = parsed.kind
  let rest = parsed.rest
  var defaultIndex = 0
  var nextActions: seq[Action] = @[]

  case cmd
  of ckTheme:
    beginThemePreviewSession()
    nextActions = buildThemeActions(rest, defaultIndex)
  of ckConfig:
    nextActions = buildConfigActions(rest)
  of ckShortcut:
    nextActions = buildShortcutActions(rest, parsed.shortcutIndex)
  of ckGroup:
    nextActions = buildGroupActions(parsed.group, rest)
  of ckSearch:
    nextActions = buildSearchActions(rest)
  of ckRun:
    nextActions = buildRunActions(rest)
  else:
    discard

  if cmd == ckNone:
    nextActions = buildDefaultActions(rest, defaultIndex)
  elif nextActions.len == 0:
    nextActions.add Action(kind: akPlaceholder, label: "No matches", exec: "")

  ctx.actions = nextActions
  updateDisplayState(cmd, defaultIndex)

## Apply the latest completed file search and rebuild matching actions.
proc pollSearchUpdates*(): bool =
  var response: SearchResponse
  while pollFileSearch(response):
    if response.generation == pendingSearchGeneration:
      pendingSearchQuery.setLen(0)
      pendingSearchGeneration = 0
      if response.complete:
        cacheSearchResults(response.query, response.paths)
      let parsed = parseCommand(ctx.input.text)
      if parsed.kind == ckSearch:
        if response.complete and parsed.rest == response.query:
          lastSearchQuery = response.query
          lastSearchResults = response.paths
        buildActions()
        result = true

# ── Perform selected action ─────────────────────────────────────────────
proc clearInput*() =
  ctx.input = LineEdit()
  ctx.lastInputChangeMs = gui.nowMs()
  buildActions()

proc resolveDmenuOutput(a: Action): bool =
  ## Record what dmenu mode prints for `a`. Typed text has no input line, so
  ## it cannot be reported in --index mode and counts as not accepted.
  if a.dmenuIndex in 0..<ctx.dmenuItems.len:
    let item = ctx.dmenuItems[a.dmenuIndex]
    ctx.dmenuOutput = if ctx.dmenuIndexMode: $item.lineIndex else: item.label
  elif ctx.dmenuIndexMode:
    return false
  else:
    ctx.dmenuOutput = a.exec
  ctx.dmenuAccepted = true
  true

proc performAction*(a: Action) =
  if a.kind == akDmenu and a.dmenuIndex in 0..<ctx.dmenuItems.len and
      ctx.dmenuItems[a.dmenuIndex].nonselectable:
    return
  ## Dmenu mode already only prints, so --dry-run changes nothing there.
  if ctx.dryRunMode and not ctx.dmenuMode:
    if a.kind == akPlaceholder:
      return
    stdout.write(a.exec & "\n")
    ctx.shouldExit = true
    return

  var exitAfter = true ## default: exit after action
  template fail(msg: string) =
    gui.notifyStatus(msg, 1600)
    exitAfter = false
  case a.kind
  of akRun:
    if not runCommand(a.exec):
      fail("Failed: " & a.label)
  of akConfig:
    if not openPathWithFallback(a.exec):
      fail("Failed: " & a.label)
  of akFile:
    if not openPathWithFallback(a.exec):
      fail("Failed to open: " & a.label)
  of akApp, akAppAction:
    var success = false
    if a.appIndex in 0..<ctx.allApps.len:
      let app = ctx.allApps[a.appIndex]
      let name = if a.kind == akApp: app.name else: a.desktopName
      let icon = if a.kind == akApp: app.icon else: a.desktopIcon
      let expansion = parser.expandExecArgs(a.exec, name, icon, app.desktopFile)
      let args = expansion.args
      if expansion.valid and args.len > 0:
        if app.terminal:
          success = spawnInTerminal(args, app.workingDir)
        else:
          success = spawnProcess(args[0], args[1..^1], app.workingDir)
      if success:
        recordAppLaunch(app)
    if not success:
      fail("Failed: " & a.label)
  of akDmenu:
    discard resolveDmenuOutput(a)
  of akShortcut:
    case a.shortcutMode
    of smUrl:
      if not openUrl(a.exec):
        fail("Failed: " & a.label)
    of smShell:
      var success = true
      case a.powerMode
      of pamSpawn:
        success = spawnShellCommand(a.exec)
      of pamTerminal:
        success = runCommand(a.exec)
      if not success:
        fail("Failed: " & a.label)
    of smFile:
      let expanded = a.exec.expandTilde()
      if not fileExists(expanded) and not dirExists(expanded):
        fail("Not found: " & shortenPath(expanded, 50))
      elif not openPathWithFallback(expanded):
        fail("Failed to open: " & shortenPath(expanded, 50))
    if exitAfter and a.stayOpen:
      exitAfter = false
  of akTheme:
    ## Apply and persist, but DO NOT reset selection or exit.
    applyThemeAndColors(ctx.config, a.exec, doNotify = false, doRedraw = false)
    discard saveLastTheme()
    endThemePreviewSession(true)
    clearInput()
    gui.redrawWindow()
    exitAfter = false
  of akPlaceholder:
    exitAfter = false
  if a.kind == akDmenu:
    ctx.shouldExit = true
  elif exitAfter:
    ctx.shouldExit = true

proc acceptTypedText*(): bool =
  ## Dmenu mode: return the raw typed input as the selection, like dmenu/rofi.
  if not ctx.dmenuMode or ctx.input.text.len == 0:
    return false
  performAction(Action(kind: akDmenu, label: ctx.input.text, exec: ctx.input.text))
  true

proc activateCurrentSelection*() =
  if ctx.selectedIndex in 0..<ctx.actions.len:
    let current = ctx.actions[ctx.selectedIndex]
    if current.kind == akPlaceholder and acceptTypedText():
      return
    performAction(current)

proc refreshThemePreview() =
  ## Re-apply the preview for the selected row when the input is a theme command.
  updateThemePreview(parseCommand(ctx.input.text).kind == ckTheme, ctx.selectedIndex)

proc moveSelectionBy*(step: int) =
  if ctx.actions.len == 0: return
  var newIndex = ctx.selectedIndex + step
  if newIndex < 0: newIndex = 0
  if newIndex > ctx.actions.len - 1: newIndex = ctx.actions.len - 1
  if newIndex == ctx.selectedIndex: return
  ctx.selectedIndex = newIndex
  let visibleRows = gui.visibleRowCount()
  if ctx.selectedIndex < ctx.viewOffset:
    ctx.viewOffset = ctx.selectedIndex
  elif ctx.selectedIndex >= ctx.viewOffset + visibleRows:
    ctx.viewOffset = ctx.selectedIndex - visibleRows + 1
    if ctx.viewOffset < 0: ctx.viewOffset = 0
  refreshThemePreview()

proc jumpToTop*() =
  if ctx.actions.len == 0: return
  ctx.selectedIndex = 0
  ctx.viewOffset = 0
  refreshThemePreview()

proc jumpToBottom*() =
  if ctx.actions.len == 0: return
  ctx.selectedIndex = ctx.actions.len - 1
  let start = ctx.actions.len - gui.visibleRowCount()
  ctx.viewOffset = if start > 0: start else: 0
  refreshThemePreview()

proc selectIndex*(index: int) =
  ## Select action `index`, scrolling it into view.
  moveSelectionBy(index - ctx.selectedIndex)

proc openContainingFolder*(): bool =
  ## Shift+Enter on a file result: open its parent directory instead.
  if ctx.selectedIndex notin 0..<ctx.actions.len:
    return false
  var a = ctx.actions[ctx.selectedIndex]
  if a.kind != akFile:
    return false
  a.exec = parentDir(a.exec)
  a.label = "folder of " & a.label
  performAction(a)
  true
