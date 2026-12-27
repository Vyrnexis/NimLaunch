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

proc selectable*(index: int): bool =
  ## False for a dmenu row marked `nonselectable`, such as a heading.
  let a = ctx.actions[index]
  a.kind != akDmenu or a.dmenuIndex notin 0..<ctx.dmenuItems.len or
    not ctx.dmenuItems[a.dmenuIndex].nonselectable

proc firstSelectable(): int =
  for i in 0..<ctx.actions.len:
    if selectable(i):
      return i
  -1

# ── Build ctx.actions and display state ────────────────────────────────────────
proc buildActions*() =
  ## Populate actions (with their highlight spans) from the current input.
  if ctx.dmenuMode:
    ctx.actions = buildDmenuActions(ctx.input.text)
    updateDisplayState(ckNone, max(firstSelectable(), 0))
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
  of ckCommands:
    nextActions = buildCommandActions(rest)
  else:
    discard

  if cmd == ckNone:
    nextActions = buildDefaultActions(rest, defaultIndex)
  elif nextActions.len == 0:
    nextActions.add Action(kind: akPlaceholder, label: "No matches", exec: "")

  ## `:g` is complete, but may also be the start of `:gh`. Lists of their own
  ## (themes, config files, groups) are left alone.
  if parsed.bareWord.len > 0 and nextActions.len == 1:
    nextActions.add longerCommands(parsed.bareWord)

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
        cacheSearchResults(response.query, response.hits)
      let parsed = parseCommand(ctx.input.text)
      if parsed.kind == ckSearch:
        if response.complete and parsed.rest == response.query:
          lastSearchQuery = response.query
          lastSearchHits = response.hits
        buildActions()
        result = true

# ── Replacing the input ─────────────────────────────────────────────────
proc inputChanged*() =
  ## Re-filter after the search box text changed.
  ctx.lastInputChangeMs = gui.nowMs()
  buildActions()

proc syncVimCommand*() =
  ctx.input = LineEdit(text: ctx.vim.prefix & ctx.vim.line.text,
      cursor: ctx.vim.prefix.len + ctx.vim.line.cursor)
  inputChanged()

proc openVimCommand*(initial: string = "") =
  gui.clearTextComposition()
  if not ctx.vim.active:
    ctx.vim.savedInput = ctx.input.text
    ctx.vim.savedSelectedIndex = ctx.selectedIndex
    ctx.vim.savedViewOffset = ctx.viewOffset
    ctx.vim.restorePending = true
  if initial.len > 0 and (initial[0] == ':' or initial[0] == '!'):
    ctx.vim.prefix = initial[0 .. 0]
    ctx.vim.line.text = initial[1 .. ^1]
  else:
    ctx.vim.prefix = ""
    if initial.len == 0 and ctx.vim.lastSearch.len > 0:
      ctx.vim.line.text = ctx.vim.lastSearch
    else:
      ctx.vim.line.text = initial
  ctx.vim.line.cursor = ctx.vim.line.text.len
  ctx.vim.active = true
  ctx.vim.pendingG = false
  syncVimCommand()

proc fillCommand(text: string) =
  ## Put a picked command into the input for its argument. Vim mode shows the
  ## input only in the command bar, so open that.
  if ctx.config.vimMode:
    openVimCommand(text)
  else:
    ctx.input = LineEdit(text: text, cursor: text.len)
    inputChanged()

# ── Confirmation ────────────────────────────────────────────────────────
proc confirming*(): bool =
  ## True while the list is the "Cancel / Yes" pair.
  ctx.actions.len > 0 and ctx.actions[0].kind == akCancel

var confirmOrigin: tuple[selected, offset: int] ## the row that asked

proc leaveConfirmation() =
  ## Back to the list, on the row the confirmation came from.
  buildActions()
  if confirmOrigin.selected in 0..<ctx.actions.len:
    ctx.selectedIndex = confirmOrigin.selected
    ctx.viewOffset = confirmOrigin.offset

proc showConfirmation(a: Action) =
  const yesPrefix = "Yes: "
  var yes = a
  yes.confirm = false
  yes.label = yesPrefix & a.label
  for span in yes.spans.mitems:
    span[0] += yesPrefix.len
  confirmOrigin = (ctx.selectedIndex, ctx.viewOffset)
  ctx.actions = @[Action(kind: akCancel, label: "Cancel"), yes]
  ctx.selectedIndex = 0
  ctx.viewOffset = 0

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
  if a.kind == akPlaceholder and a.exec.len > 0:
    gui.notifyStatus(a.exec, 1600)
    return
  ## These only change the list, so they behave the same with --dry-run.
  if a.kind == akCancel:
    leaveConfirmation()
    return
  if a.kind == akCommand:
    fillCommand(a.exec & " ")
    return
  if a.confirm:
    showConfirmation(a)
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
  of akPlaceholder, akCommand, akCancel:
    exitAfter = false
  if a.kind == akDmenu:
    ctx.shouldExit = true
  elif exitAfter:
    ctx.shouldExit = true
  elif confirming():
    ## "Yes" on a stay_open or failed action: back to the list it came from.
    leaveConfirmation()

proc acceptTypedText*(): bool =
  ## Dmenu mode: return the raw typed input as the selection, like dmenu/rofi.
  if not ctx.dmenuMode or ctx.input.text.len == 0:
    return false
  performAction(Action(kind: akDmenu, label: ctx.input.text, exec: ctx.input.text))
  true

proc activateCurrentSelection*() =
  if ctx.selectedIndex in 0..<ctx.actions.len:
    ## A copy: performing it may replace ctx.actions.
    var current = ctx.actions[ctx.selectedIndex]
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
  ## Headings are skipped; with none beyond them the selection stays.
  let direction = if step < 0: -1 else: 1
  while newIndex in 0..<ctx.actions.len and not selectable(newIndex):
    newIndex += direction
  if newIndex notin 0..<ctx.actions.len or newIndex == ctx.selectedIndex: return
  ctx.selectedIndex = newIndex
  let visibleRows = gui.visibleRowCount()
  if ctx.selectedIndex < ctx.viewOffset:
    ctx.viewOffset = ctx.selectedIndex
    ## Show the headings above the first row too, as many as fit.
    if ctx.selectedIndex == firstSelectable():
      ctx.viewOffset = max(ctx.selectedIndex - visibleRows + 1, 0)
  elif ctx.selectedIndex >= ctx.viewOffset + visibleRows:
    ctx.viewOffset = ctx.selectedIndex - visibleRows + 1
    if ctx.viewOffset < 0: ctx.viewOffset = 0
  refreshThemePreview()

proc jumpToTop*() =
  if ctx.actions.len == 0: return
  ctx.selectedIndex = max(firstSelectable(), 0)
  ctx.viewOffset = max(ctx.selectedIndex - gui.visibleRowCount() + 1, 0)
  refreshThemePreview()

proc jumpToBottom*() =
  if ctx.actions.len == 0: return
  var last = ctx.actions.len - 1
  while last > 0 and not selectable(last):
    dec last
  ctx.selectedIndex = last
  ## Trailing headings must not push the selected row out of view.
  ctx.viewOffset = clamp(ctx.actions.len - gui.visibleRowCount(), 0, last)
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
