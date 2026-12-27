## input.nim — key handling, Vim mode, and window event helpers.

import std/strutils
import sdl3
import ./[state, line_edit, app_core, gui]

proc executeVimCommand*()
proc closeVimCommand*(restoreInput = false; preserveBuffer = false)
proc appendTextInput*(txt: string)

type FocusState* = object
  hadFocus*: bool
  startMs*: int64
  lastGainMs*: int64

proc sanitizePastedText(text: string): string =
  ## Normalize pasted text into a single-line launcher query/command.
  result = newStringOfCap(text.len)
  var lastWasSpace = false
  for ch in text:
    case ch
    of '\0':
      discard
    of '\r', '\n', '\t':
      if not lastWasSpace:
        result.add ' '
        lastWasSpace = true
    else:
      result.add ch
      lastWasSpace = ch == ' '
  result = result.strip()

proc readClipboardText(primaryFallback = true): string =
  proc consume(raw: cstring): string =
    if raw == nil:
      return ""
    ## A password may start or end with spaces: only drop the line end.
    result =
      if ctx.passwordMode: ($raw).strip(chars = {'\r', '\n'})
      else: sanitizePastedText($raw)
    sdlFree(cast[pointer](raw))

  if hasClipboardText():
    result = consume(getClipboardText())
    if result.len > 0:
      return result

  if primaryFallback and hasPrimarySelectionText():
    result = consume(getPrimarySelectionText())

proc pasteInputText*(): bool =
  let pasted = readClipboardText(primaryFallback = true)
  if pasted.len == 0:
    return false
  appendTextInput(pasted)
  true

when gui.WindowDebug:
  proc handleTextEditing*(ev: Event) =
    if not gui.ownsWindowID(ev.edit.windowID):
      return
    let preview =
      if ctx.passwordMode: "<hidden>"
      elif ev.edit.text == nil: ""
      else: $ev.edit.text
    echo "[window-debug] text-editing text=\"", preview,
        "\" start=", ev.edit.start,
        " length=", ev.edit.length,
        " vimActive=", ctx.vim.active

  proc handleTextEditingCandidates*(ev: Event) =
    if not gui.ownsWindowID(ev.edit_candidates.windowID):
      return
    var sample: seq[string] = @[]
    let total = max(0, ev.edit_candidates.num_candidates)
    let limit = min(total, 3)
    for i in 0 ..< limit:
      let cand = ev.edit_candidates.candidates[i]
      sample.add(if ctx.passwordMode: "<hidden>"
                 elif cand == nil: "" else: $cand)
    echo "[window-debug] text-editing-candidates count=",
        ev.edit_candidates.num_candidates,
        " selected=", ev.edit_candidates.selected_candidate,
        " horizontal=", ev.edit_candidates.horizontal,
        " sample=", sample.join(" | ")

proc shouldExitOnFocusLoss*(fs: FocusState): bool =
  ## Exit only after initial grace period and a small delay after last focus gain.
  let now = gui.nowMs()
  let armed = (now - fs.startMs) > 300
  let postGain = (now - fs.lastGainMs) > 150
  fs.hadFocus and armed and postGain

type EditResult* = enum
  erIgnored,     # not an editing key
  erNone,        # editing key with nothing to do
  erCursorMoved,
  erTextChanged

proc handleEditKey*(edit: var LineEdit; sym: Keycode; ctrlHeld: bool): EditResult =
  ## Editing keys shared by the search box and the Vim command bar.
  template changed(deleted: bool): EditResult =
    if deleted: erTextChanged else: erNone

  if ctrlHeld:
    case sym
    of uint32(ord('h')):
      return changed(edit.deleteBefore())
    of uint32(ord('u')):
      return changed(edit.deleteToStart())
    of uint32(ord('w')):
      return changed(edit.deleteWordBefore())
    of uint32(ord('a')):
      edit.cursor = 0
      return erCursorMoved
    of uint32(ord('e')):
      edit.cursor = edit.text.len
      return erCursorMoved
    else:
      discard
  case sym
  of SDLK_BACKSPACE:
    changed(edit.deleteBefore())
  of SDLK_DELETE:
    changed(edit.deleteAfter())
  of SDLK_LEFT:
    edit.moveRune(-1)
    erCursorMoved
  of SDLK_RIGHT:
    edit.moveRune(1)
    erCursorMoved
  else:
    erIgnored

proc handleVimCommandKey*(sym: Keycode; ctrlHeld: bool): bool =
  ## Handle Vim command-line keys. Return true if the key was consumed.
  ## Backspace on an empty bar closes it.
  if ctx.vim.line.text.len == 0 and
      (sym == SDLK_BACKSPACE or (ctrlHeld and sym == uint32(ord('h')))):
    closeVimCommand(restoreInput = true, preserveBuffer = false)
    return true
  case handleEditKey(ctx.vim.line, sym, ctrlHeld)
  of erTextChanged:
    syncVimCommand()
    true
  of erCursorMoved:
    ## Moving the cursor does not re-run the search.
    ctx.input.cursor = ctx.vim.prefix.len + ctx.vim.line.cursor
    true
  of erNone:
    true
  of erIgnored:
    case sym
    of SDLK_RETURN:
      executeVimCommand()
      true
    of SDLK_ESCAPE:
      let restore = ctx.vim.line.text.len == 0
      closeVimCommand(restoreInput = restore, preserveBuffer = true)
      true
    else:
      ## Printable characters are handled by TextInput; do not block.
      false

proc handleVimNormalKey*(sym: Keycode; modState: Keymod): bool =
  ## Handle Vim-mode nav keys when not in command-line. Return true if consumed.
  let shiftHeld = (modState and KMOD_SHIFT) != 0

  case sym
  of uint32(ord('g')):
    if shiftHeld:
      ctx.vim.pendingG = false
      jumpToBottom()
    elif ctx.vim.pendingG:
      ctx.vim.pendingG = false
      jumpToTop()
    else:
      ctx.vim.pendingG = true
    true
  of uint32(ord('j')):
    ctx.vim.pendingG = false
    moveSelectionBy(1)
    true
  of uint32(ord('k')):
    ctx.vim.pendingG = false
    moveSelectionBy(-1)
    true
  of uint32(ord('h')):
    ctx.vim.pendingG = false
    if ctx.input.deleteBefore():
      inputChanged()
    true
  of uint32(ord('l')):
    ctx.vim.pendingG = false
    activateCurrentSelection()
    true
  of SDLK_ESCAPE:
    ctx.shouldExit = true
    true
  else:
    ctx.vim.pendingG = false
    false

proc handleVimKey*(sym: Keycode; modState: Keymod): bool =
  if ctx.vim.active:
    handleVimCommandKey(sym, (modState and KMOD_CTRL) != 0)
  else:
    handleVimNormalKey(sym, modState)

proc resetVimState*() =
  ctx.vim = VimCommandState()

proc closeVimCommand*(restoreInput = false; preserveBuffer = false) =
  gui.clearTextComposition()
  let savedInput = ctx.vim.savedInput
  let savedSelected = ctx.vim.savedSelectedIndex
  let savedOffset = ctx.vim.savedViewOffset
  let savedBuffer = ctx.vim.prefix & ctx.vim.line.text
  if savedBuffer.len == 0:
    ctx.vim.lastSearch = ""
  elif preserveBuffer and (savedBuffer[0] != ':' and savedBuffer[0] != '!'):
    ctx.vim.lastSearch = savedBuffer
  ctx.vim.line = LineEdit()
  ctx.vim.prefix = ""
  ctx.vim.active = false
  ctx.vim.pendingG = false

  if restoreInput and ctx.vim.restorePending:
    ctx.input = LineEdit(text: savedInput, cursor: savedInput.len)
    inputChanged()

    if ctx.actions.len > 0:
      let clampedSel = max(0, min(savedSelected, ctx.actions.len - 1))
      let visibleRows = gui.visibleRowCount()
      let maxOffset = max(0, ctx.actions.len - visibleRows)
      var newOffset = max(0, min(savedOffset, maxOffset))
      if clampedSel < newOffset:
        newOffset = clampedSel
      elif clampedSel >= newOffset + visibleRows:
        newOffset = max(0, clampedSel - visibleRows + 1)
      ctx.selectedIndex = clampedSel
      ctx.viewOffset = newOffset
    else:
      ctx.selectedIndex = 0
      ctx.viewOffset = 0

  ctx.vim.savedInput = ""
  ctx.vim.savedSelectedIndex = 0
  ctx.vim.savedViewOffset = 0
  ctx.vim.restorePending = false

proc executeVimCommand*() =
  ## Run the selected row. The list already follows the bar's text, so it is
  ## not rebuilt: that would throw away the row picked with the arrow keys.
  gui.clearTextComposition()
  if ctx.passwordMode:
    ## Exactly as typed, spaces included; an empty bar stays open.
    discard acceptTypedText()
    return
  if ctx.selectedIndex in 0..<ctx.actions.len and
      (confirming() or ctx.actions[ctx.selectedIndex].kind == akCommand):
    activateCurrentSelection() # these rows keep the bar open
    return
  let trimmed = (ctx.vim.prefix & ctx.vim.line.text).strip()
  closeVimCommand(preserveBuffer = false)
  if trimmed.len == 0:
    return
  ctx.input = LineEdit(text: trimmed, cursor: trimmed.len)
  if trimmed[0] != ':' and trimmed[0] != '!':
    ctx.vim.lastSearch = trimmed
  activateCurrentSelection()

proc appendTextInput*(txt: string) =
  if txt.len == 0: return
  if ctx.config.vimMode and ctx.vim.active:
    ctx.vim.line.insert(txt)
    syncVimCommand()
  else:
    ctx.input.insert(txt)
    inputChanged()

proc handleWindowEvent*(ev: Event; focus: var FocusState): bool =
  ## Handle window lifecycle/resize events and report whether a redraw is needed.
  var needsRedraw = false
  case ev.window.`type`
  of EVENT_WINDOW_FOCUS_GAINED:
    focus.hadFocus = true
    focus.lastGainMs = gui.nowMs()
    needsRedraw = true
  of EVENT_WINDOW_SHOWN, EVENT_WINDOW_EXPOSED:
    discard gui.refreshMetrics()
    needsRedraw = true
  of EVENT_WINDOW_RESIZED, EVENT_WINDOW_PIXEL_SIZE_CHANGED,
      EVENT_WINDOW_DISPLAY_CHANGED, EVENT_WINDOW_DISPLAY_SCALE_CHANGED:
    needsRedraw = gui.refreshMetrics() or needsRedraw
  of EVENT_WINDOW_FOCUS_LOST, EVENT_WINDOW_HIDDEN, EVENT_WINDOW_MINIMIZED:
    gui.clearTextComposition()
    if shouldExitOnFocusLoss(focus):
      ctx.shouldExit = true
  else:
    discard

  when gui.WindowDebug:
    let m = gui.windowMetrics()
    let l = gui.layoutMetrics()
    echo "[window-debug] event=", $ev.window.`type`,
        " data=", ev.window.data1, "x", ev.window.data2,
        " win=", m.winW, "x", m.winH,
        " drawable=", m.drawW, "x", m.drawH,
        " layout=", l.logicalW, "x", l.logicalH,
        " display=", l.displayID,
        " displayScale=", l.displayScale,
        " pixelDensity=", l.pixelDensity,
        " contentScale=", l.contentScale,
        " line=", l.lineH,
        " icon=", l.iconSlot,
        " scale=", l.scale,
        " redraw=", needsRedraw

  needsRedraw

proc handleNavigationKey(sym: Keycode; modState: Keymod): bool =
  ## Handle list navigation and activation keys shared by all input modes.
  let shiftHeld = (modState and KMOD_SHIFT) != 0
  let ctrlHeld = (modState and KMOD_CTRL) != 0
  if ctrlHeld and (sym == uint32(ord('n')) or sym == uint32(ord('p'))):
    moveSelectionBy(if sym == uint32(ord('n')): 1 else: -1)
    return true
  case sym
  of SDLK_TAB:
    moveSelectionBy(if shiftHeld: -1 else: 1)
    true
  of SDLK_RETURN:
    activateCurrentSelection()
    true
  of SDLK_UP:
    moveSelectionBy(-1)
    true
  of SDLK_DOWN:
    moveSelectionBy(1)
    true
  of SDLK_PAGEUP:
    if ctx.actions.len > 0:
      moveSelectionBy(-gui.visibleRowCount())
    true
  of SDLK_PAGEDOWN:
    if ctx.actions.len > 0:
      moveSelectionBy(gui.visibleRowCount())
    true
  of SDLK_HOME:
    jumpToTop()
    true
  of SDLK_END:
    jumpToBottom()
    true
  else:
    false

proc handleKeyDown*(ev: Event; focus: var FocusState): bool =
  ## Keypad Enter is Enter in every mode.
  let sym = if ev.key.key == SDLK_KP_ENTER: SDLK_RETURN else: ev.key.key
  let modState = ev.key.`mod`
  let ctrlHeld = (modState and KMOD_CTRL) != 0
  let shiftHeld = (modState and KMOD_SHIFT) != 0
  var handled = false
  focus.hadFocus = true
  if ctrlHeld and sym == uint32(ord('v')):
    handled = pasteInputText()
  elif shiftHeld and sym == SDLK_INSERT:
    handled = pasteInputText()
  elif shiftHeld and sym == SDLK_RETURN and
      (openContainingFolder() or acceptTypedText()):
    handled = true
  elif ctx.config.vimMode:
    handled = handleVimKey(sym, modState)
    if not handled:
      handled = handleNavigationKey(sym, modState)
  else:
    case handleEditKey(ctx.input, sym, ctrlHeld)
    of erTextChanged:
      inputChanged()
      handled = true
    of erCursorMoved, erNone:
      handled = true
    of erIgnored:
      if sym == SDLK_ESCAPE:
        ctx.shouldExit = true
        handled = true
      else:
        handled = handleNavigationKey(sym, modState)

  handled

proc handleTextInput*(ev: Event; focus: var FocusState): bool =
  let s = $ev.text.text
  focus.hadFocus = true
  if ctx.config.vimMode and not ctx.vim.active and s.len > 0:
    case s[0]
    of '/':
      ctx.vim.pendingG = false
      openVimCommand("")
      return true
    of ':':
      ctx.vim.pendingG = false
      openVimCommand(":")
      return true
    of '!':
      ctx.vim.pendingG = false
      openVimCommand("!")
      return true
    else:
      ctx.vim.pendingG = false
      return true
  appendTextInput(s)
  true

var wheelRemainder = 0.0 ## fractional scroll left over from smooth wheels

proc handleMouseWheel*(ev: Event): bool =
  ## Scroll the selection one row per wheel notch; touchpad fractions add up.
  if not gui.ownsWindowID(ev.wheel.windowID):
    return false
  var dy = ev.wheel.y.float
  if ev.wheel.direction == MOUSEWHEEL_FLIPPED:
    dy = -dy
  wheelRemainder += dy
  let rows = int(wheelRemainder) # truncates toward zero
  if rows == 0:
    return false
  wheelRemainder -= rows.float
  moveSelectionBy(-rows)
  true

proc handleMouseButton*(ev: Event): bool =
  ## Left click selects a row; clicking the selected row or double-clicking runs it.
  if not gui.ownsWindowID(ev.button.windowID) or ev.button.button != 1:
    return false
  let row = gui.rowAt(ev.button.x, ev.button.y)
  if row < 0 or not selectable(row):
    return false
  ## A double-click that opened a confirmation must not also hit "Yes".
  if row == ctx.selectedIndex or (ev.button.clicks >= 2 and not confirming()):
    selectIndex(row)
    activateCurrentSelection()
  else:
    selectIndex(row)
  true
