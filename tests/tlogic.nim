import std/[algorithm, assertions, json, os, osproc, unicode, strutils, tables, sequtils]
import sdl3
import sdl3_ttf
import ../src/themes
import ../src/[state, layout, parser, fuzzy, app_core, actions, line_edit, usage, input, proc_utils,
    settings, apps_cache, search, gui, paths, font_fallback]

block font_drives_layout:
  for fontHeight in [12, 16, 24, 32, 48, 64]:
    let input = LayoutInput(
      canvasHeight: 2000,
      requestedRows: 10,
      configuredLineHeight: 22,
      fontLineHeight: fontHeight,
      overlayLineHeight: max(10, fontHeight - 2),
      iconMinimum: 18,
      textPadding: 4,
      outerMargin: 10,
      rowGap: 6,
      commandExtraHeight: 6,
      commandBottomGap: 4,
      vimMode: false,
      showIcons: true)
    let computed = computeLayout(input)
    doAssert computed.rowHeight >= fontHeight + 4
    doAssert computed.visibleRows == 10
    doAssert computed.desiredHeight >= computed.contentTop + 10 * computed.rowHeight

block small_canvas_reduces_visible_rows:
  let computed = computeLayout(LayoutInput(
    canvasHeight: 180,
    requestedRows: 20,
    configuredLineHeight: 22,
    fontLineHeight: 32,
    overlayLineHeight: 30,
    iconMinimum: 18,
    textPadding: 4,
    outerMargin: 10,
    rowGap: 6,
    commandExtraHeight: 6,
    commandBottomGap: 4,
    vimMode: false,
    showIcons: true))
  doAssert computed.visibleRows < 20
  doAssert computed.contentTop + computed.visibleRows * computed.rowHeight <=
      computed.contentBottom

block empty_quoted_argument_is_preserved:
  doAssert tokenize("program \"\" tail") == @["program", "", "tail"]
  doAssert expandExecArgs("program \"\" tail").args == @["program", "", "tail"]
  doAssert expandExecArgs("program %f tail").args == @["program", "tail"]

block unicode_highlights_are_valid:
  let text = "Café 東京"
  var spans: seq[(int, int)]
  doAssert fuzzyMatch("é東", text, "", spans) != NoMatch
  doAssert spans.len == 2
  for (start, length) in spans:
    doAssert validateUtf8(text[start..<start + length]) == -1
  doAssert fuzzyScore("é", "É", "") != NoMatch

proc resetSearchState() =
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dmenuMode = false
  ctx.shortcuts = @[]
  ctx.groupQueryModes.clear()
  ctx.recentApps = @[]
  ctx.appUsage.clear()
  ctx.themePreviewActive = false

proc testApp(name: string; genericName = ""; keywords: seq[string] = @[]): DesktopApp =
  DesktopApp(name: name, nameLower: unicode.toLower(name), exec: name.toLowerAscii,
      desktopId: name & ".desktop", genericName: genericName,
      genericLower: unicode.toLower(genericName), keywords: keywords,
      keywordsLower: keywords.mapIt(unicode.toLower(it)))

proc rowNames(): seq[string] =
  for act in ctx.actions:
    result.add act.label

block generic_name_and_keywords_rank_below_name_matches:
  resetSearchState()
  ctx.allApps = @[
    testApp("Calculator"),
    testApp("Falkon", genericName = "Web Browser"),
    testApp("Konqueror", keywords = @["Internet", "browser"]),
    testApp("Browser Settings"),
    testApp("Superbrowser")]
  ctx.input.text = "browser"
  buildActions()
  doAssert rowNames() == @["Browser Settings", "Superbrowser", "Konqueror", "Falkon"]
  doAssert ctx.actions[0].spans == @[(0, 7)]
  doAssert ctx.actions[1].spans == @[(5, 7)]
  doAssert ctx.actions[2].spans.len == 0
  doAssert ctx.actions[3].spans.len == 0
  ctx.input.text = "web brow"
  buildActions()
  doAssert rowNames() == @["Falkon"]
  ctx.allApps = @[]
  ctx.input.text = ""

block acronym_and_subsequence_find_apps_with_exact_highlights:
  resetSearchState()
  ctx.allApps = @[
    testApp("Visual Studio Code"),
    testApp("Firefox"),
    testApp("Calculator")]
  ctx.input.text = "vsc"
  buildActions()
  doAssert rowNames() == @["Visual Studio Code"]
  doAssert ctx.actions[0].spans == @[(0, 1), (7, 1), (14, 1)]
  ctx.input.text = "ffx"
  buildActions()
  doAssert rowNames() == @["Firefox"]
  doAssert ctx.actions[0].spans == @[(0, 1), (4, 1), (6, 1)]
  ctx.input.text = "fierfox"
  buildActions()
  doAssert rowNames() == @["Firefox"]
  doAssert ctx.actions[0].spans.len == 1
  ctx.input.text = "zzz"
  buildActions()
  doAssert ctx.actions[0].kind == akPlaceholder
  doAssert ctx.actions[0].spans.len == 0
  ctx.allApps = @[]
  ctx.input.text = ""

block desktop_action_rows_share_the_app_spans:
  resetSearchState()
  var app = testApp("Terminal")
  app.desktopActions = @[DesktopEntryAction(name: "New Window", exec: "term -n")]
  ctx.allApps = @[app]
  ctx.input.text = "term"
  buildActions()
  doAssert ctx.actions.len == 2
  doAssert ctx.actions[1].kind == akAppAction
  doAssert ctx.actions[0].spans == @[(0, 4)]
  doAssert ctx.actions[1].spans == @[(0, 4)]
  ctx.allApps = @[]
  ctx.input.text = ""

block config_and_group_filters_use_the_matcher:
  resetSearchState()
  ctx.configFilesLoaded = true
  ctx.configFilesCache = @["init.lua", "my-kitty.conf", "kitty.conf"]
  ctx.input.text = ":c kit"
  buildActions()
  doAssert rowNames() == @["kitty.conf", "my-kitty.conf"]
  doAssert ctx.actions[0].spans == @[(0, 3)]
  doAssert ctx.actions[1].spans == @[(3, 3)]
  ctx.configFilesCache = @[]
  ctx.shortcuts = @[
    Shortcut(label: "Wikipedia", base: "u", mode: smUrl, group: "web"),
    Shortcut(label: "Search Web", base: "u", mode: smUrl, group: "web")]
  ctx.groupQueryModes["web"] = gqmFilter
  ctx.input.text = ":web web"
  buildActions()
  doAssert rowNames() == @["Search Web"]
  doAssert ctx.actions[0].spans == @[(7, 3)]
  ctx.shortcuts = @[]
  ctx.groupQueryModes.clear()
  ctx.input.text = ""

block run_and_shortcut_rows_highlight_the_typed_text:
  resetSearchState()
  ctx.input.text = "!ls -l"
  buildActions()
  doAssert ctx.actions[0].kind == akRun
  doAssert ctx.actions[0].spans == @[(5, 5)]
  ctx.shortcuts = @[Shortcut(prefix: "g", label: "Google", base: "u{query}", mode: smUrl)]
  ctx.input.text = ":g cats"
  buildActions()
  doAssert ctx.actions[0].label == "Google cats"
  doAssert ctx.actions[0].spans == @[(7, 4)]
  ctx.shortcuts = @[]
  ctx.input.text = ""

block dmenu_matches_use_unicode_lowercase_and_spans:
  resetSearchState()
  ctx.dmenuMode = true
  ctx.dmenuItems = @[
    DmenuItem(label: "alpha", labelLower: "alpha"),
    DmenuItem(label: "Éclair", labelLower: unicode.toLower("Éclair"))]
  ctx.input.text = "ÉCL"
  buildActions()
  doAssert rowNames() == @["Éclair"]
  doAssert ctx.actions[0].spans == @[(0, 4)]
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]
  ctx.input.text = ""

block unicode_path_shortening_is_valid:
  let shortened = shortenPath("/tmp/東京/📄-résumé.txt", 12)
  doAssert shortened.runeLen <= 12
  doAssert validateUtf8(shortened) == -1

block vim_backspace_does_not_drop_later_text:
  ctx.config.vimMode = true
  ctx.vim.active = true
  ctx.vim.line = LineEdit(text: "ab", cursor: 2)
  doAssert handleVimCommandKey(SDLK_BACKSPACE, false)
  var event: Event
  event.text.text = "c"
  var focus: FocusState
  doAssert handleTextInput(event, focus)
  doAssert ctx.vim.line.text == "ac"

block vim_command_bar_cursor_editing:
  ctx.config.vimMode = true
  var focus: FocusState
  proc typeText(s: string) =
    var event: Event
    event.text.text = cstring(s)
    doAssert handleTextInput(event, focus)
  proc key(sym: Keycode; ctrl = false) =
    doAssert handleVimCommandKey(sym, ctrl)
  proc setBar(prefix, buffer: string; cursor: int) =
    ctx.vim.active = true
    ctx.vim.prefix = prefix
    ctx.vim.line = LineEdit(text: buffer, cursor: cursor)
    syncVimCommand()
  # insert in the middle, cursor tracks the prefix
  setBar(":", "ac", 1)
  doAssert ctx.input.cursor == 2
  typeText("b")
  doAssert ctx.vim.line.text == "abc" and ctx.vim.line.cursor == 2
  doAssert ctx.input.text == ":abc" and ctx.input.cursor == 3
  # Left/Right over a multi-byte rune, without re-running the search
  setBar("", "aéb", 4)
  ctx.lastInputChangeMs = 0
  key(SDLK_LEFT)
  doAssert ctx.vim.line.cursor == 3 and ctx.input.cursor == 3
  doAssert ctx.lastInputChangeMs == 0
  key(SDLK_LEFT)
  doAssert ctx.vim.line.cursor == 1
  key(SDLK_RIGHT)
  doAssert ctx.vim.line.cursor == 3
  # Ctrl+A / Ctrl+E stay inside the buffer
  setBar(":", "abc", 2)
  key(uint32(ord('a')), ctrl = true)
  doAssert ctx.vim.line.cursor == 0 and ctx.input.cursor == 1
  key(uint32(ord('e')), ctrl = true)
  doAssert ctx.vim.line.cursor == 3 and ctx.input.cursor == 4
  # Delete mid-buffer and at the end
  setBar("", "abc", 1)
  key(SDLK_DELETE)
  doAssert ctx.vim.line.text == "ac" and ctx.vim.line.cursor == 1
  setBar("", "ac", 2)
  key(SDLK_DELETE)
  doAssert ctx.vim.line.text == "ac" and ctx.vim.active
  # Backspace at cursor 0 with text does nothing
  setBar("", "ac", 0)
  key(SDLK_BACKSPACE)
  doAssert ctx.vim.line.text == "ac" and ctx.vim.line.cursor == 0 and ctx.vim.active
  # Ctrl+W deletes the word before the cursor
  setBar("", "foo bar baz", 7)
  key(uint32(ord('w')), ctrl = true)
  doAssert ctx.vim.line.text == "foo  baz" and ctx.vim.line.cursor == 4
  # Ctrl+U deletes only before the cursor
  setBar("", "foobar", 3)
  key(uint32(ord('u')), ctrl = true)
  doAssert ctx.vim.line.text == "bar" and ctx.vim.line.cursor == 0
  ctx.vim = VimCommandState()

block same_name_apps_keep_distinct_identity:
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.input.text = ""
  ctx.allApps = @[
    DesktopApp(name: "Editor", nameLower: "editor", exec: "one",
        desktopId: "one.desktop"),
    DesktopApp(name: "Editor", nameLower: "editor", exec: "two",
        desktopId: "two.desktop")]
  ctx.recentApps = @["one.desktop"]
  buildActions()
  doAssert ctx.actions.len == 2
  doAssert appIdentity(ctx.allApps[ctx.actions[0].appIndex]) == "one.desktop"
  doAssert appIdentity(ctx.allApps[ctx.actions[1].appIndex]) == "two.desktop"

block shell_wrapper_accepts_trailing_syntax:
  for command in ["true;", "true &", "printf ok | cat", "true # final comment"]:
    let generated = buildShellCommand(command, "/bin/sh", hold = true).fullCmd
    let process = startProcess("/bin/sh", args = @["-n", "-c", generated])
    doAssert process.waitForExit() == 0
    process.close()

block theme_choice_uses_state_file:
  let root = getTempDir() / "nimlaunch-theme-state"
  let oldStateHome = getEnv("XDG_STATE_HOME")
  defer:
    putEnv("XDG_STATE_HOME", oldStateHome)
    if dirExists(root):
      removeDir(root)
  putEnv("XDG_STATE_HOME", root)
  ctx.config.themeName = "New"
  doAssert saveLastTheme()
  doAssert readFile(root / "nimlaunch/theme") == "New\n"

block expired_status_requests_clear_redraw:
  gui.statusText = "done"
  gui.statusUntilMs = 0
  doAssert gui.needsTimedRedraw()
  doAssert gui.statusText.len == 0

block dmenu_dry_run_behaves_like_dmenu:
  ctx.dryRunMode = true
  ctx.dmenuMode = true
  ctx.dmenuAccepted = false
  ctx.shouldExit = false
  performAction(Action(kind: akDmenu, exec: "selected"))
  doAssert ctx.shouldExit
  doAssert ctx.dmenuAccepted
  doAssert ctx.dmenuOutput == "selected"
  ctx.dryRunMode = false
  ctx.dmenuMode = false

block desktop_id_precedence_honours_hidden_override:
  let root = getTempDir() / "nimlaunch-desktop-precedence"
  let userData = root / "user"
  let systemData = root / "system"
  let cacheData = root / "cache"
  createDir(userData / "applications")
  createDir(systemData / "applications")
  defer:
    if dirExists(root):
      removeDir(root)
  let oldDataHome = getEnv("XDG_DATA_HOME")
  let oldDataDirs = getEnv("XDG_DATA_DIRS")
  let oldCacheHome = getEnv("XDG_CACHE_HOME")
  let oldLocale = getEnv("LC_ALL")
  defer:
    putEnv("XDG_DATA_HOME", oldDataHome)
    putEnv("XDG_DATA_DIRS", oldDataDirs)
    putEnv("XDG_CACHE_HOME", oldCacheHome)
    putEnv("LC_ALL", oldLocale)
  putEnv("XDG_DATA_HOME", userData)
  putEnv("XDG_DATA_DIRS", systemData)
  putEnv("XDG_CACHE_HOME", cacheData)
  putEnv("LC_ALL", "C")
  writeFile(systemData / "applications/example.desktop",
      "[Desktop Entry]\nName=System\nExec=system-app\n")
  writeFile(userData / "applications/example.desktop",
      "[Desktop Entry]\nName=Hidden\nExec=user-app\nHidden=true\n")
  loadApplications()
  doAssert ctx.allApps.len == 0
  writeFile(userData / "applications/example.desktop",
      "[Desktop Entry]\nName=User\nName[fr]=Utilisateur\n" &
      "Exec=user-app\nPath=/tmp\n")
  loadApplications()
  doAssert ctx.allApps.len == 1
  doAssert ctx.allApps[0].desktopId == "example.desktop"
  doAssert ctx.allApps[0].exec == "user-app"
  doAssert ctx.allApps[0].workingDir == "/tmp"
  putEnv("LC_ALL", "fr_FR.UTF-8")
  loadApplications()
  doAssert ctx.allApps[0].name == "Utilisateur"

block try_exec_changes_invalidate_application_cache:
  let root = getTempDir() / "nimlaunch-tryexec-cache"
  let userData = root / "user"
  let systemData = root / "system"
  let cacheData = root / "cache"
  let executable = root / "available-command"
  createDir(userData / "applications")
  createDir(systemData / "applications")
  defer:
    if dirExists(root):
      removeDir(root)
  let oldDataHome = getEnv("XDG_DATA_HOME")
  let oldDataDirs = getEnv("XDG_DATA_DIRS")
  let oldCacheHome = getEnv("XDG_CACHE_HOME")
  defer:
    putEnv("XDG_DATA_HOME", oldDataHome)
    putEnv("XDG_DATA_DIRS", oldDataDirs)
    putEnv("XDG_CACHE_HOME", oldCacheHome)
  putEnv("XDG_DATA_HOME", userData)
  putEnv("XDG_DATA_DIRS", systemData)
  putEnv("XDG_CACHE_HOME", cacheData)
  writeFile(executable, "#!/bin/sh\nexit 0\n")
  setFilePermissions(executable, {fpUserRead, fpUserWrite, fpUserExec})
  writeFile(userData / "applications/tryexec.desktop",
      "[Desktop Entry]\nName=Conditional\nExec=conditional\nTryExec=" &
      executable & "\n")
  loadApplications()
  doAssert ctx.allApps.len == 1
  removeFile(executable)
  loadApplications()
  doAssert ctx.allApps.len == 0

block cache_hit_skips_scan_until_try_exec_program_appears:
  let root = getTempDir() / "nimlaunch-tryexec-install"
  let userData = root / "user"
  let systemData = root / "system"
  let cacheData = root / "cache"
  let binDir = root / "bin"
  createDir(userData / "applications")
  createDir(systemData / "applications")
  createDir(binDir)
  defer:
    if dirExists(root):
      removeDir(root)
  let oldDataHome = getEnv("XDG_DATA_HOME")
  let oldDataDirs = getEnv("XDG_DATA_DIRS")
  let oldCacheHome = getEnv("XDG_CACHE_HOME")
  let oldPath = getEnv("PATH")
  defer:
    putEnv("XDG_DATA_HOME", oldDataHome)
    putEnv("XDG_DATA_DIRS", oldDataDirs)
    putEnv("XDG_CACHE_HOME", oldCacheHome)
    putEnv("PATH", oldPath)
  putEnv("XDG_DATA_HOME", userData)
  putEnv("XDG_DATA_DIRS", systemData)
  putEnv("XDG_CACHE_HOME", cacheData)
  ## PATH is part of the cache key, so it must stay fixed during the test.
  putEnv("PATH", binDir & ":" & oldPath)
  writeFile(userData / "applications/plain.desktop",
      "[Desktop Entry]\nName=Plain\nExec=plain\n")
  writeFile(userData / "applications/later.desktop",
      "[Desktop Entry]\nName=Later\nExec=later\nTryExec=nimlaunch-later-cmd\n")
  loadApplications()
  doAssert ctx.allApps.len == 1
  doAssert ctx.allApps[0].name == "Plain"

  ## An edited cache is returned verbatim only when the next load is a hit.
  let cacheFile = cacheDir() / "apps.json"
  let cached = parseJson(readFile(cacheFile))
  doAssert cached["tryExecs"].len == 1
  cached["apps"][0]["name"] = newJString("FromCache")
  writeFile(cacheFile, $cached)
  loadApplications()
  doAssert ctx.allApps.len == 1
  doAssert ctx.allApps[0].name == "FromCache"

  ## Installing the TryExec program invalidates the cache and adds the entry.
  let program = binDir / "nimlaunch-later-cmd"
  writeFile(program, "#!/bin/sh\nexit 0\n")
  setFilePermissions(program, {fpUserRead, fpUserWrite, fpUserExec})
  loadApplications()
  doAssert ctx.allApps.len == 2
  doAssert ctx.allApps[0].name == "Later"
  doAssert ctx.allApps[1].name == "Plain"

block desktop_working_directory_reaches_spawn:
  let root = getTempDir() / "nimlaunch-working-directory"
  let output = root / "pwd.txt"
  createDir(root)
  defer:
    if dirExists(root):
      removeDir(root)
  doAssert spawnProcess("/bin/sh", ["-c", "pwd > \"$1\"", "sh", output], root)
  for _ in 0..<200:
    if fileExists(output):
      break
    sleep(10)
  doAssert fileExists(output)
  doAssert readFile(output).strip() == root

block background_search_returns_without_blocking_request:
  let root = getTempDir() / "nimlaunch-search-worker"
  createDir(root)
  defer:
    stopSearchWorker()
    if dirExists(root):
      removeDir(root)
  let oldHome = getEnv("HOME")
  defer: putEnv("HOME", oldHome)
  putEnv("HOME", root)
  startSearchWorker()
  let generation = requestFileSearch("nothing-matches-this-query")
  doAssert generation > 0
  var response: SearchResponse
  var received = false
  for _ in 0..<500:
    if pollFileSearch(response):
      received = true
      break
    sleep(10)
  doAssert received
  doAssert response.generation == generation
  doAssert response.query == "nothing-matches-this-query"

block vim_mode_keeps_navigation_keys:
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22, vimMode: true)
  ctx.vim = VimCommandState()
  ctx.actions = @[Action(kind: akRun, label: "one"), Action(kind: akRun, label: "two")]
  ctx.selectedIndex = 0
  ctx.viewOffset = 0
  var event: Event
  event.key.key = SDLK_DOWN
  var focus: FocusState
  doAssert handleKeyDown(event, focus)
  doAssert ctx.selectedIndex == 1
  event.key.key = SDLK_UP
  doAssert handleKeyDown(event, focus)
  doAssert ctx.selectedIndex == 0
  ctx.config.vimMode = false
  ctx.actions = @[]

block home_paths_use_tilde_and_score_higher:
  let home = getHomeDir()
  doAssert shortenPath(home & "Documents/notes.txt") == "~/Documents/notes.txt"
  let homeNoSlash = homeDirNoSlash()
  doAssert not homeNoSlash.endsWith("/")
  let depth = homeNoSlash.count('/')
  let inHome = scoreSearchCandidate("notes", "notes", "notes.txt",
      homeNoSlash & "/notes.txt", homeNoSlash, depth)
  let inDocs = scoreSearchCandidate("notes", "notes", "notes.txt",
      homeNoSlash & "/a/b/notes.txt", homeNoSlash, depth)
  let outside = scoreSearchCandidate("notes", "notes", "notes.txt",
      "/usr/share/notes.txt", homeNoSlash, depth)
  doAssert inHome > inDocs
  doAssert inDocs > outside

block file_search_ranks_names_only:
  const Home = "/home/u"
  let depth = Home.count('/')
  proc score(query, path: string): int =
    scoreSearchCandidate(query, query, path.extractFilename, path, Home, depth)
  doAssert score("notes", "/home/u/notes/readme.md") == NoMatch
  ## A dotfile in $HOME leads for a word of its name, not for stray letters.
  doAssert score("bash", "/home/u/.bashrc") > score("bash", "/home/u/d/bash.txt")
  doAssert score("sh", "/home/u/.bash_history") < score("sh", "/home/u/d/shop.txt")

block file_search_finds_folders_hidden_and_ignored_files:
  if findExe("fd").len > 0:
    let root = getTempDir() / "nimlaunch-search-types"
    removeDir(root)
    let oldHome = getEnv("HOME")
    let oldConfig = getEnv("XDG_CONFIG_HOME")
    defer:
      stopSearchWorker()
      putEnv("HOME", oldHome)
      putEnv("XDG_CONFIG_HOME", oldConfig)
      removeDir(root)
    putEnv("HOME", root)
    putEnv("XDG_CONFIG_HOME", root / "config")
    createDir(root / "needle-dir")
    createDir(root / "repo" / ".git" / "needle-git")
    writeFile(root / "repo" / ".gitignore", "needle-ignored\n")
    writeFile(root / "repo" / "needle-ignored", "")
    writeFile(root / ".needle-hidden", "")
    for skipped in [".cache", "node_modules", "Trash"]:
      createDir(root / skipped)
      writeFile(root / skipped / "needle-skipped", "")
    let generation = requestFileSearch("needle")
    var response: SearchResponse
    for _ in 0..<500:
      if pollFileSearch(response):
        break
      sleep(10)
    doAssert response.generation == generation
    doAssert response.hits.paths.sorted == @[root / ".needle-hidden",
        root / "needle-dir", root / "repo" / "needle-ignored"]
    ## Folders are marked in the list.
    resetSearchState()
    lastSearchQuery = "needle"
    lastSearchHits = response.hits
    ctx.lastInputChangeMs = -SearchDebounceMs
    let rows = buildSearchActions("needle")
    doAssert rows.anyIt(it.label.startsWith("needle-dir/ — "))
    doAssert rows.anyIt(it.label.startsWith(".needle-hidden — "))
    lastSearchQuery = ""
    lastSearchHits = SearchHits()

block fallback_fonts_load_on_demand_and_keep_the_line_height:
  ## Needs real fonts; skipped where they are not installed.
  const Primary = "/usr/share/fonts/TTF/DejaVuSans.ttf"
  if fileExists(Primary) and findExe("fc-match").len > 0 and sdl3_ttf.init():
    defer: sdl3_ttf.quit()
    var font = openFont(Primary, 16)
    var fallbacks: Fallbacks
    doAssert not fallbacks.cover("plain ascii — Ω", [(font, 16)])
    doAssert fallbacks.files.len == 0
    let added = fallbacks.cover("a 日 \u{1F525}\u200D", [(font, 16)])
    doAssert added == (fallbacks.files.len > 0)
    doAssert not fallbacks.cover("\u{1F525} 日", [(font, 16)])
    if added and fontHasGlyph(font, 0x65E5):
      doAssert fallbacks.textSize(font, "日")[0] > 0
    let emoji = fallbacks.textSize(font, "\u{1F525}")
    doAssert emoji[0] <= 2 * getFontHeight(font).int
    doAssert emoji[1] <= 2 * getFontHeight(font).int
    ## Reopening after a size change needs no new lookup.
    let files = fallbacks.files
    closeFont(font)
    fallbacks.close()
    font = openFont(Primary, 32)
    fallbacks.reopen([(font, 32)])
    doAssert not fallbacks.cover("日\u{1F525}", [(font, 32)])
    doAssert fallbacks.files == files
    closeFont(font)
    fallbacks.close()
    ## A line taller than the bitmap glyphs scales them up to the measured width.
    font = openFont(Primary, 200)
    fallbacks.reopen([(font, 200)])
    let big = fallbacks.renderSurface(font, "\u{1F525}", Color(a: 255))
    doAssert not big.isNil
    var lastRow = 0
    let bytes = cast[ptr UncheckedArray[uint8]](big.pixels)
    for y in 0 ..< big.h.int:
      for x in 0 ..< big.w.int:
        if bytes[y * big.pitch.int + x * 4 + 3] > 0: lastRow = y
    doAssert lastRow > big.h.int * 3 div 4
    destroySurface(big)
    closeFont(font)
    fallbacks.close()

block terminal_desktop_apps_use_terminal_argv:
  let cmd = @["htop", "--tree"]
  doAssert terminalCommandArgs("kitty", @[], cmd) == @["-e", "htop", "--tree"]
  doAssert terminalCommandArgs("alacritty", @["--class", "x"], cmd) ==
      @["--class", "x", "-e", "htop", "--tree"]
  doAssert terminalCommandArgs("gnome-terminal", @[], cmd) == @["--", "htop", "--tree"]
  doAssert terminalCommandArgs("xfce4-terminal", @[], cmd) == @["-x", "htop", "--tree"]
  doAssert terminalCommandArgs("kgx", @[], cmd) == @["--", "htop", "--tree"]
  doAssert terminalCommandArgs("wezterm", @[], cmd, wezSeparator = true) ==
      @["start", "--", "htop", "--tree"]
  doAssert terminalCommandArgs("wezterm", @[], cmd) == @["start", "htop", "--tree"]

block dmenu_returns_typed_text_without_match:
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dryRunMode = false
  ctx.dmenuMode = true
  ctx.dmenuItems = @[DmenuItem(label: "alpha", labelLower: "alpha")]
  ctx.dmenuAccepted = false
  ctx.dmenuOutput = ""
  ctx.shouldExit = false
  ctx.input.text = "zzz-new-name"
  buildActions()
  doAssert ctx.actions.len == 1
  doAssert ctx.actions[0].kind == akPlaceholder
  activateCurrentSelection()
  doAssert ctx.dmenuAccepted
  doAssert ctx.dmenuOutput == "zzz-new-name"
  doAssert ctx.shouldExit
  # Shift+Enter returns the typed text even when a row matches.
  ctx.dmenuAccepted = false
  ctx.dmenuOutput = ""
  ctx.shouldExit = false
  ctx.input.text = "alp"
  buildActions()
  doAssert ctx.actions[0].kind == akDmenu
  var event: Event
  event.key.key = SDLK_RETURN
  event.key.`mod` = Keymod(KMOD_SHIFT)
  var focus: FocusState
  doAssert handleKeyDown(event, focus)
  doAssert ctx.dmenuOutput == "alp"
  doAssert ctx.shouldExit
  # Plain Enter with an empty query and no match does nothing.
  ctx.dmenuAccepted = false
  ctx.shouldExit = false
  ctx.dmenuItems = @[]
  ctx.input.text = ""
  buildActions()
  activateCurrentSelection()
  doAssert not ctx.dmenuAccepted
  doAssert not ctx.shouldExit
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]
  ctx.input.text = ""

block password_is_masked_and_returned_as_typed:
  ## Multi-byte text: one bullet per character, the caret after the second one.
  doAssert masked(LineEdit(text: "é東x", cursor: "é東".len)) ==
      LineEdit(text: "•••", cursor: "••".len)
  let saved = ctx
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22, prompt: "P: ",
      cursor: "_")
  ctx.dryRunMode = false
  ctx.dmenuMode = true
  ctx.passwordMode = true
  ctx.dmenuItems = @[]
  ctx.dmenuAccepted = false
  ctx.shouldExit = false
  ctx.input = LineEdit()
  buildActions()
  doAssert rowNames() == @["Type, then press Enter"]
  activateCurrentSelection()
  doAssert not ctx.dmenuAccepted and not ctx.shouldExit
  ctx.input = LineEdit(text: " pässword ", cursor: " pä".len)
  buildActions()
  doAssert rowNames() == @["Type, then press Enter"]
  doAssert promptLineText(1000) == "P: •••_•••••••"
  activateCurrentSelection()
  doAssert ctx.dmenuOutput == " pässword " and ctx.shouldExit
  ## Vim command bar: masked, and Enter does not strip.
  ctx.config.vimMode = true
  ctx.vim = VimCommandState()
  ctx.input = LineEdit()
  ctx.dmenuAccepted = false
  ctx.shouldExit = false
  openVimCommand("")
  executeVimCommand()
  doAssert ctx.vim.active and not ctx.dmenuAccepted
  appendTextInput("  h:x ")
  doAssert commandBarText(1000) == "••••••_"
  executeVimCommand()
  doAssert ctx.dmenuOutput == "  h:x " and ctx.shouldExit
  ctx = saved

block theme_filter_selects_best_match_not_stale_row:
  resetSearchState()
  ctx.themeList = BuiltinThemes
  ctx.config.themeName = "Nord"
  ctx.input.text = ":t"
  buildActions()
  doAssert ctx.actions[ctx.selectedIndex].label == "Nord"
  ctx.input.text = ":t l"
  buildActions()
  doAssert ctx.selectedIndex == 0
  doAssert ctx.actions[0].kind == akTheme
  doAssert ctx.themePreviewCurrent == ctx.actions[0].exec
  endThemePreviewSession(false)
  ctx.input.text = ""
  ctx.actions = @[]

block narrowing_search_drops_non_matching_paths:
  ## By name only: a match in a parent directory does not count.
  let paths = @["/home/u/Notes.txt", "/home/u/notes/readme.md", "/home/u/other.txt"]
  doAssert narrowSearchPaths(paths, "notes") == @["/home/u/Notes.txt"]
  doAssert narrowSearchPaths(paths, "notes.t") == @["/home/u/Notes.txt"]
  doAssert narrowSearchPaths(paths, "zzz").len == 0

block dmenu_line_parses_row_options:
  let plain = parseDmenuLine("Plain")
  doAssert plain.label == "Plain" and plain.iconName == "" and plain.meta == ""
  let full = parseDmenuLine("Fire\0icon\x1ffirefox\x1fmeta\x1fWeb Browser\x1fnonselectable\x1ftrue\x1fbogus\x1fx")
  doAssert full.label == "Fire"
  doAssert full.iconName == "firefox"
  doAssert full.meta == "Web Browser" and full.metaLower == "web browser"
  doAssert full.nonselectable
  doAssert not parseDmenuLine("A\0nonselectable\x1ffalse").nonselectable
  doAssert parseDmenuLine("A\0icon").iconName == ""

block dmenu_meta_matches_rank_below_label:
  resetSearchState()
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dmenuMode = true
  ctx.dmenuItems = @[parseDmenuLine("Zeta\0meta\x1fbrowser"),
      parseDmenuLine("Browser tool")]
  ctx.input.text = "browser"
  buildActions()
  doAssert rowNames() == @["Browser tool", "Zeta"]
  doAssert ctx.actions[1].dmenuIndex == 0
  doAssert ctx.actions[1].spans.len == 0
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]
  ctx.input.text = ""

block dmenu_nonselectable_and_index_output:
  resetSearchState()
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dryRunMode = false
  ctx.dmenuMode = true
  ctx.dmenuItems = parseDmenuInput("Header\0nonselectable\x1ftrue\n\nRow\n")
  ctx.input.text = ""
  buildActions()
  doAssert ctx.actions.len == 2 and ctx.actions[1].dmenuIndex == 1
  doAssert ctx.actions[1].exec == ""
  ctx.shouldExit = false
  ctx.dmenuAccepted = false
  performAction(ctx.actions[0])
  doAssert not ctx.dmenuAccepted and not ctx.shouldExit
  performAction(ctx.actions[1])
  doAssert ctx.dmenuAccepted and ctx.dmenuOutput == "Row" and ctx.shouldExit
  ctx.dmenuIndexMode = true
  ctx.dmenuAccepted = false
  performAction(ctx.actions[1])
  doAssert ctx.dmenuOutput == "2" # the blank line still counts
  # Typed text has no input line.
  ctx.dmenuAccepted = false
  performAction(Action(kind: akDmenu, exec: "typed"))
  doAssert not ctx.dmenuAccepted
  ctx.dmenuIndexMode = false
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]
  ctx.shouldExit = false

block dmenu_empty_query_lists_current_items:
  resetSearchState()
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dmenuMode = true
  ctx.dmenuItems = @[parseDmenuLine("one")]
  ctx.input.text = ""
  buildActions()
  doAssert rowNames() == @["one"]
  ctx.dmenuItems = @[parseDmenuLine("two"), parseDmenuLine("three")]
  buildActions()
  doAssert rowNames() == @["two", "three"]
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]

block input_editing_follows_cursor:
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dmenuMode = false
  ctx.vim = VimCommandState()
  var focus: FocusState
  proc typeText(txt: string) =
    var event: Event
    event.text.text = cstring(txt)
    doAssert handleTextInput(event, focus)
  proc key(sym: Keycode; ctrl = false) =
    var event: Event
    event.key.key = sym
    event.key.`mod` = if ctrl: Keymod(KMOD_CTRL) else: Keymod(0)
    doAssert handleKeyDown(event, focus)
  template checkInput(expected: string; at: int) =
    doAssert ctx.input == LineEdit(text: expected, cursor: at)
  clearInput()
  typeText("héllo")
  checkInput("héllo", 6)
  for _ in 0 ..< 4:
    key(SDLK_LEFT)
  typeText("X")
  checkInput("hXéllo", 2)
  key(SDLK_BACKSPACE)
  checkInput("héllo", 1)
  key(SDLK_DELETE)
  checkInput("hllo", 1)
  key(uint32(ord('e')), ctrl = true)
  typeText(" wor")
  key(uint32(ord('w')), ctrl = true)
  checkInput("hllo ", 5)
  key(SDLK_LEFT)
  key(uint32(ord('u')), ctrl = true)
  checkInput(" ", 0)
  key(SDLK_LEFT)
  checkInput(" ", 0)
  clearInput()
  checkInput("", 0)
block selecting_by_index_scrolls_into_view:
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.actions = @[]
  for i in 0 ..< 30:
    ctx.actions.add Action(kind: akRun, label: $i)
  ctx.selectedIndex = 0
  ctx.viewOffset = 0
  selectIndex(25)
  doAssert ctx.selectedIndex == 25
  doAssert ctx.viewOffset <= 25 and ctx.viewOffset + visibleRowCount() > 25
  selectIndex(2)
  doAssert ctx.selectedIndex == 2 and ctx.viewOffset <= 2

block shift_enter_opens_folder_of_file_result:
  ctx.config = Config(maxVisibleItems: 10, lineHeight: 22)
  ctx.dryRunMode = true
  ctx.shouldExit = false
  ctx.actions = @[Action(kind: akFile, label: "a.txt", exec: "/tmp/dir/a.txt")]
  ctx.selectedIndex = 0
  doAssert openContainingFolder()
  doAssert ctx.shouldExit
  ctx.shouldExit = false
  ctx.actions = @[Action(kind: akRun, label: "x", exec: "x")]
  doAssert not openContainingFolder()
  ctx.dryRunMode = false
  ctx.shouldExit = false

block row_hit_testing_maps_clicks_to_actions:
  ctx.config = Config(winWidth: 500, maxVisibleItems: 10, lineHeight: 22)
  ctx.actions = @[Action(kind: akRun, label: "a"), Action(kind: akRun, label: "b")]
  ctx.viewOffset = 0
  var firstY = 0.0
  while rowAt(10.0, firstY) != 0:
    firstY += 1.0
    doAssert firstY < 1000.0
  var secondY = firstY
  while rowAt(10.0, secondY) != 1:
    secondY += 1.0
    doAssert secondY < 2000.0
  let lineH = secondY - firstY
  doAssert firstY > 0.0 and rowAt(10.0, firstY - 1.0) == -1
  doAssert rowAt(10.0, firstY + lineH) == 1
  doAssert rowAt(10.0, firstY + 2 * lineH) == -1
  doAssert rowAt(-5.0, firstY) == -1
  ctx.viewOffset = 1
  doAssert rowAt(10.0, firstY) == 1
  ctx.viewOffset = 0

block config_files_match_relative_paths:
  resetSearchState()
  let root = getTempDir() / "nimlaunch-config-files"
  let oldConfigHome = getEnv("XDG_CONFIG_HOME")
  defer:
    putEnv("XDG_CONFIG_HOME", oldConfigHome)
    removeDir(root)
    ctx.configFilesLoaded = false
    ctx.configFilesCache = @[]
    ctx.input.text = ""
  removeDir(root)
  for rel in ["sway/config", "foo/kitty.conf", "kitty/theme.conf", "a.txt"]:
    createDir(parentDir(root / rel))
    writeFile(root / rel, "")
  putEnv("XDG_CONFIG_HOME", root)
  ctx.configFilesLoaded = false
  ctx.input.text = ":c"
  buildActions()
  doAssert rowNames() == @["a.txt", "foo/kitty.conf", "kitty/theme.conf",
      "sway/config"]
  ctx.input.text = ":c sway"
  buildActions()
  doAssert rowNames() == @["sway/config"]
  doAssert ctx.actions[0].exec == root / "sway/config"
  doAssert ctx.actions[0].spans == @[(0, 4)]
  ctx.input.text = ":c kit"
  buildActions()
  doAssert rowNames() == @["foo/kitty.conf", "kitty/theme.conf"]
  doAssert ctx.actions[0].spans == @[(4, 3)]
  doAssert ctx.actions[1].spans == @[(0, 3)]

block empty_query_appends_nothing_without_placeholder:
  resetSearchState()
  ctx.shortcuts = @[
    Shortcut(prefix: "l", base: "loginctl lock-session", mode: smShell),
    Shortcut(prefix: "q", base: "echo {query}", mode: smShell),
    Shortcut(prefix: "u", base: "https://x/", mode: smUrl)]
  for (input, exec) in [(":l", "loginctl lock-session"), (":q", "echo ''"),
      (":l a b", "loginctl lock-session 'a b'"), (":u a b", "https://x/a%20b")]:
    ctx.input.text = input
    buildActions()
    doAssert ctx.actions[0].exec == exec, ctx.actions[0].exec
  ctx.shortcuts = @[]
  ctx.input.text = ""

block dmenu_input_keeps_source_line_numbers:
  let items = parseDmenuInput("a\r\n\nb\rc\n")
  doAssert items.mapIt(it.label) == @["a", "b\rc"]
  doAssert items.mapIt(it.lineIndex) == @[0, 2]
  doAssert parseDmenuInput("").len == 0

block secondary_text_beats_a_weak_label_match:
  resetSearchState()
  ctx.allApps = @[testApp("Bxrxoxwxsxexr"),
      testApp("Fxoxxxtxoo", keywords = @["foto"])]
  ctx.input.text = "browser"
  ctx.allApps[0].keywords = @["browser"]
  ctx.allApps[0].keywordsLower = @["browser"]
  buildActions()
  doAssert rowNames() == @["Bxrxoxwxsxexr"]
  doAssert ctx.actions[0].spans.len == 0
  ctx.allApps = @[]
  ctx.dmenuMode = true
  ctx.dmenuItems = @[parseDmenuLine("bxrxoxwxsxexr"),
      parseDmenuLine("Bxrxoxwxsxexr two\0meta\x1fbrowser")]
  buildActions()
  doAssert ctx.actions[0].dmenuIndex == 1
  doAssert ctx.actions[0].spans.len == 0
  doAssert ctx.actions[1].spans.len > 0
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]
  ctx.input.text = ""

block short_file_search_explains_itself:
  resetSearchState()
  ctx.input.text = ":s a"
  buildActions()
  if fileSearchAvailable():
    doAssert rowNames() == @["Type at least 2 characters"]
  ctx.input.text = ""

block dry_run_ignores_placeholder_rows:
  ctx.dryRunMode = true
  ctx.shouldExit = false
  performAction(Action(kind: akPlaceholder, label: "No matches"))
  doAssert not ctx.shouldExit
  ctx.dryRunMode = false

block keypad_enter_acts_as_enter:
  resetSearchState()
  ctx.dryRunMode = true
  ctx.dmenuMode = true
  ctx.dmenuItems = @[]
  var focus: FocusState
  var event: Event
  event.key.key = SDLK_KP_ENTER
  proc press(vimMode: bool; shift = false): string =
    ctx.config.vimMode = vimMode
    event.key.`mod` = if shift: Keymod(KMOD_SHIFT) else: Keymod(0)
    ctx.shouldExit = false
    ctx.dmenuOutput = ""
    ctx.actions = @[Action(kind: akDmenu, label: "row", exec: "row")]
    ctx.selectedIndex = 0
    doAssert handleKeyDown(event, focus)
    ctx.dmenuOutput
  ctx.input.text = "typed"
  doAssert press(vimMode = false) == "row"
  doAssert press(vimMode = false, shift = true) == "typed"
  ## In the Vim bar Enter runs the selected row of the list as it stands.
  ctx.dmenuItems = @[parseDmenuLine("zed")]
  ctx.vim = VimCommandState(active: true, line: LineEdit(text: "zed"))
  doAssert press(vimMode = true) == "row"
  ctx.config.vimMode = false
  ctx.vim = VimCommandState()
  ctx.dmenuItems = @[]
  ctx.dmenuMode = false
  ctx.dryRunMode = false
  ctx.shouldExit = false
  ctx.actions = @[]
  ctx.input.text = ""

block command_bar_draws_the_caret:
  resetSearchState()
  ctx.config.cursor = "_"
  ctx.vim = VimCommandState(active: true, line: LineEdit(text: "abc", cursor: 1))
  doAssert commandBarText(1000) == "a_bc"
  ctx.vim = VimCommandState(active: true)
  doAssert commandBarText(1000) == "_"
  ctx.vim = VimCommandState()

block font_substitutes_are_not_matches:
  doAssert fontFamilyMatches("Dejavu:size=16", "DejaVu Sans")
  doAssert fontFamilyMatches("noto sans", "Foo,Noto Sans Mono")
  doAssert not fontFamilyMatches("JetBrains Mono:size=15", "DejaVu Sans")

block sdl_hints_do_not_reach_the_environment:
  resetSearchState()
  delEnv("SDL_APP_ID")
  delEnv("SDL_VIDEO_DRIVER")
  ctx.config.appId = "nimlaunch-menu"
  ctx.config.videoDriver = "x11"
  applySdlHints()
  doAssert $getHint("SDL_APP_ID") == "nimlaunch-menu"
  doAssert $getHint("SDL_VIDEO_DRIVER") == "x11"
  doAssert not existsEnv("SDL_APP_ID") and not existsEnv("SDL_VIDEO_DRIVER")
  discard resetHint("SDL_APP_ID")
  discard resetHint("SDL_VIDEO_DRIVER")

block openers_run_terminal_editors_in_the_terminal:
  doAssert isTerminalEditor("/usr/bin/nvim", @[])
  doAssert isTerminalEditor("emacs", @["-nw"])
  doAssert not isTerminalEditor("emacs", @[])
  doAssert not isTerminalEditor("code", @[])
  let root = getTempDir() / "nimlaunch-openers"
  let outFile = root / "out"
  let oldPath = getEnv("PATH")
  let oldVisual = getEnv("VISUAL")
  let oldEditor = getEnv("EDITOR")
  defer:
    putEnv("PATH", oldPath)
    putEnv("VISUAL", oldVisual)
    putEnv("EDITOR", oldEditor)
    removeDir(root)
    ctx.config.terminalExe = ""
  removeDir(root)
  createDir(root)
  proc script(name: string) =
    writeFile(root / name, "#!/bin/sh\nprintf '%s\\n' \"$*\" > '" & outFile & "'\n")
    setFilePermissions(root / name, {fpUserRead, fpUserWrite, fpUserExec})
  proc output(): string =
    for _ in 0 ..< 500:
      if fileExists(outFile) and readFile(outFile).endsWith("\n"):
        result = readFile(outFile).strip()
        removeFile(outFile)
        return
      sleep(10)
  putEnv("PATH", root)
  putEnv("VISUAL", "")
  putEnv("EDITOR", "vim")
  doAssert not openUrl("https://example.org")
  script("faketerm")
  script("vim")
  ctx.config.terminalExe = "faketerm"
  writeFile(root / "doc", "")
  doAssert openPathWithFallback(root / "doc")
  doAssert output() == "-e " & root / "vim" & " " & root / "doc"
  script("xdg-open")
  doAssert openUrl("https://example.org")
  doAssert output() == "https://example.org"

proc testAction(name: string): DesktopEntryAction =
  DesktopEntryAction(name: name, exec: "run " & name,
      nameLower: unicode.toLower(name))

proc search(text: string): seq[string] =
  ctx.input = LineEdit(text: text, cursor: text.len)
  buildActions()
  rowNames()

block program_name_finds_apps_from_a_word_start:
  resetSearchState()
  var editor = testApp("Advanced Network Configuration")
  editor.execName = "nm-connection-editor"
  var emoji = testApp("Emoji Selector")
  emoji.execName = "plasma-emojier"
  ctx.allApps = @[editor, emoji]
  doAssert search("nm-connection-editor") == @[editor.name]
  doAssert search("plasma-emojier") == @[emoji.name]
  doAssert search("emojier") == @[emoji.name]
  doAssert ctx.actions[0].spans.len == 0
  ## Mid-word hits in the program name do not count.
  editor.name = "Zz"
  editor.nameLower = "zz"
  ctx.allApps = @[editor]
  doAssert search("onnection") == @["No applications found"]
  ctx.allApps = @[]
  discard search("")

block desktop_actions_expand_or_rank_on_their_own:
  resetSearchState()
  var fox = testApp("Firefox")
  fox.desktopActions = @[testAction("New Window"),
      testAction("New Private Window")]
  var files = testApp("Files")
  files.desktopActions = @[testAction("New Window")]
  ctx.allApps = @[files, fox]
  ## Too short to bring up actions.
  doAssert search("f") == @["Files", "Firefox"]
  doAssert search("fi") == @["Files", "Firefox"]
  ## Only the best app is expanded (the other is a typo match), with no
  ## duplicate rows.
  doAssert search("fir") == @["Firefox", "Firefox · New Window",
      "Firefox · New Private Window", "Files"]
  doAssert search("fil") == @["Files", "Files · New Window", "Firefox"]
  doAssert search("private") == @["Firefox · New Private Window"]
  doAssert ctx.actions[0].kind == akAppAction
  doAssert ctx.actions[0].desktopName == "New Private Window"
  doAssert ctx.actions[0].spans == @[(15, 7)]
  doAssert search("firefox private") == @["Firefox · New Private Window"]
  doAssert ctx.actions[0].spans == @[(0, 7), (15, 7)]
  ## Some word has to start a word of the action name.
  doAssert search("fire rivate") == @["No applications found"]
  doAssert search("window").len == 3
  ## Overlapping words merge into one span.
  doAssert search("priv private") == @["Firefox · New Private Window"]
  doAssert ctx.actions[0].spans == @[(15, 7)]
  var cafe = testApp("Café")
  cafe.desktopActions = @[testAction("Éclair Mode")]
  ctx.allApps = @[cafe]
  doAssert search("caf écl") == @["Café · Éclair Mode"]
  for (start, length) in ctx.actions[0].spans:
    doAssert validateUtf8(ctx.actions[0].label[start ..< start + length]) == -1
  ctx.allApps = @[]
  discard search("")

block own_commands_show_up_in_the_normal_view:
  resetSearchState()
  ctx.shortcuts = @[
    Shortcut(label: "Shutdown", base: "systemctl poweroff", mode: smShell,
        group: "sys", runMode: pamSpawn),
    Shortcut(prefix: "st", label: "Steam games: ", base: "steam-menu",
        mode: smShell, stayOpen: true),
    Shortcut(prefix: "g", label: "Steam search", base: "u{query}", mode: smUrl),
    Shortcut(prefix: "ssh", label: "Steam ssh", base: "ssh ", mode: smShell),
    Shortcut(prefix: "q", label: "Steam query", base: "u?q=", mode: smUrl),
    Shortcut(label: "Steam status", base: "status", mode: smShell, group: "svc"),
    Shortcut(prefix: "t", label: "Steam shadowed", base: "x", mode: smShell),
    Shortcut(label: "Steam hidden", base: "x", mode: smShell, group: "st")]
  ctx.groupQueryModes["sys"] = gqmFilter
  ctx.groupQueryModes["svc"] = gqmPass
  ctx.allApps = @[testApp("Steam"), testApp("Thing", keywords = @["steam"])]
  doAssert search("st") == @["Steam", "Thing"]
  doAssert search("steam") == @["Steam", "Thing", "Steam games · :st"]
  doAssert ctx.actions[2].spans == @[(0, 5)]
  let found = ctx.actions[2]
  doAssert search(":st")[0] == "Steam games: "
  let direct = ctx.actions[0]
  doAssert (found.kind, found.exec, found.shortcutMode, found.powerMode,
      found.stayOpen) == (direct.kind, direct.exec, direct.shortcutMode,
      direct.powerMode, direct.stayOpen)
  doAssert search("shutdown") == @["Shutdown · :sys"]
  doAssert ctx.actions[0].powerMode == pamSpawn
  doAssert search("sdn") == @["No applications found"]
  ctx.allApps = @[]
  resetSearchState()
  discard search("")

block colon_lists_commands:
  resetSearchState()
  ctx.shortcuts = @[
    Shortcut(prefix: "g", label: "Search Google: ", base: "u{query}", mode: smUrl),
    Shortcut(prefix: "g", label: "Second", base: "u", mode: smUrl),
    Shortcut(prefix: "s", label: "Shadowed", base: "u", mode: smUrl),
    Shortcut(label: "Lock", base: "l", mode: smShell, group: "sys"),
    Shortcut(label: "Reboot", base: "r", mode: smShell, group: "sys"),
    Shortcut(label: "Hidden", base: "h", mode: smShell, group: "g")]
  ctx.groupQueryModes["sys"] = gqmFilter
  doAssert search(":") == @[":t  — Themes", ":s  — Search files",
      ":c  — Config files", ":r  — Run a command", ":g  — Search Google",
      ":sys  — Lock, Reboot"]
  doAssert ctx.actions.allIt(it.kind == akCommand)
  doAssert search(":sy") == @[":sys  — Lock, Reboot"]
  doAssert ctx.actions[0].spans == @[(1, 2)]
  doAssert search(":google") == @[":g  — Search Google"]
  doAssert search(":zzz") == @["Unknown command"]
  doAssert ctx.actions[0].kind == akPlaceholder
  for dryRun in [false, true]:
    ctx.dryRunMode = dryRun
    ctx.shouldExit = false
    discard search(":sy")
    activateCurrentSelection()
    doAssert ctx.input == LineEdit(text: ":sys ", cursor: 5)
    doAssert rowNames() == @["Lock", "Reboot"]
    doAssert not ctx.shouldExit
  ctx.dryRunMode = false
  ctx.dmenuMode = true
  ctx.dmenuItems = @[parseDmenuLine("a: b")]
  doAssert search(":") == @["a: b"]
  ctx.dmenuMode = false
  ctx.dmenuItems = @[]
  resetSearchState()
  discard search("")

block picking_a_command_without_argument_runs_it:
  resetSearchState()
  ctx.shortcuts = @[
    Shortcut(prefix: "w", label: "Search Wikipedia: ", base: "u{query}", mode: smUrl),
    Shortcut(prefix: "cb", label: "Clipboard", base: "clip.sh", mode: smShell),
    Shortcut(prefix: "off", label: "Shut down", base: "off", mode: smShell, confirm: true),
    Shortcut(prefix: "wifi", label: "Wi-Fi", base: "wifi.sh", mode: smShell)]
  ctx.dryRunMode = true
  ctx.shouldExit = false
  ## A name match goes before a description match.
  doAssert search(":wi") == @[":wifi  — Wi-Fi", ":w  — Search Wikipedia"]
  doAssert search(":cli") == @[":cb  — Clipboard"]
  activateCurrentSelection()
  doAssert ctx.shouldExit
  ctx.shouldExit = false
  discard search(":of")
  activateCurrentSelection()
  doAssert confirming() and not ctx.shouldExit
  ## A finished name still shows the longer ones, until a space follows.
  doAssert search(":w") == @["Search Wikipedia: ", ":wifi  — Wi-Fi"]
  doAssert ctx.selectedIndex == 0
  doAssert search(":w ") == @["Search Wikipedia: "]
  ## Text after an unfinished name must not run the command it begins.
  doAssert search(":wif x") == @["Unknown command"]
  doAssert search(":wif ") == @[":wifi  — Wi-Fi"]
  ctx.dryRunMode = false
  resetSearchState()
  discard search("")

block text_after_a_complete_command_is_an_argument:
  resetSearchState()
  proc exec(base: string; mode: ShortcutMode): string =
    ctx.shortcuts = @[Shortcut(prefix: "x", base: base, mode: mode)]
    buildShortcutActions("a b", 0)[0].exec
  doAssert exec("clip.sh", smShell) == "clip.sh 'a b'"
  doAssert exec("clip.sh ", smShell) == "clip.sh 'a b'"
  doAssert exec("run --x=", smShell) == "run --x='a b'"
  doAssert exec("run {query} end", smShell) == "run 'a b' end"
  doAssert exec("https://x/", smUrl) == "https://x/a%20b"
  resetSearchState()

block pass_group_shows_its_actions_before_text_is_typed:
  resetSearchState()
  ctx.shortcuts = @[Shortcut(label: "status: ", base: "st {query}", mode: smShell, group: "svc")]
  ctx.groupQueryModes["svc"] = gqmPass
  ctx.shouldExit = false
  doAssert search(":svc") == @["status …"]
  activateCurrentSelection()
  doAssert not ctx.shouldExit and rowNames() == @["status …"]
  resetSearchState()

block spaces_around_a_query_are_ignored:
  resetSearchState()
  ctx.allApps = @[testApp("Firefox"), testApp("Files")]
  doAssert search("  firefox  ") == @["Firefox"]
  doAssert search("  ").len == 2
  ctx.allApps = @[]
  resetSearchState()

block dmenu_headings_are_skipped:
  resetSearchState()
  ctx.dmenuMode = true
  const Heading = "\0nonselectable\x1ftrue\n"
  ctx.dmenuItems = parseDmenuInput("H1" & Heading & "a\nH2" & Heading &
      "b\nend" & Heading)
  discard search("")
  doAssert ctx.selectedIndex == 1
  for (step, expected) in [(1, 3), (1, 3), (-1, 1), (-1, 1)]:
    moveSelectionBy(step)
    doAssert ctx.selectedIndex == expected
  jumpToBottom()
  doAssert ctx.selectedIndex == 3
  jumpToTop()
  doAssert ctx.selectedIndex == 1
  ## More headings than fit on screen: the selected row stays visible.
  let headings = repeat("H" & Heading, 60)
  ctx.dmenuItems = parseDmenuInput(headings & "a\nb\n" & headings)
  discard search("")
  proc selectedIsVisible(): bool =
    ctx.selectedIndex - ctx.viewOffset in 0..<visibleRowCount()
  jumpToBottom()
  doAssert ctx.selectedIndex == 61 and selectedIsVisible()
  jumpToTop()
  doAssert ctx.selectedIndex == 60 and selectedIsVisible()
  ctx.dmenuItems = @[]
  ctx.dmenuMode = false
  resetSearchState()

block dmenu_input_returns_the_typed_text:
  resetSearchState()
  ctx.dmenuMode = true
  ctx.dmenuInputMode = true
  ctx.dmenuItems = parseDmenuInput("2 = 2\nother")
  doAssert search("") == @["2 = 2", "other"]
  for (step, expected) in [(0, "2"), (1, "2 = 2")]:
    doAssert search("2") == @["2", "2 = 2", "other"]
    ctx.dmenuAccepted = false
    moveSelectionBy(step)
    activateCurrentSelection()
    doAssert ctx.dmenuAccepted and ctx.dmenuOutput == expected
  ctx.dmenuAccepted = false
  ctx.dmenuInputMode = false
  ctx.dmenuItems = @[]
  ctx.dmenuMode = false
  ctx.shouldExit = false
  resetSearchState()
  discard search("")

block narrowing_a_file_search_is_immediate:
  if fileSearchAvailable():
    resetSearchState()
    searchCache.clear()
    lastSearchQuery = "needle"
    lastSearchHits = SearchHits(paths: @["/nowhere/needle-1"])
    ctx.lastInputChangeMs = nowMs()
    doAssert buildSearchActions("needle-1")[0].kind == akFile
    doAssert lastSearchBuildMs >= ctx.lastInputChangeMs
    ## Anything else waits for a pause in typing.
    ctx.lastInputChangeMs = nowMs()
    doAssert buildSearchActions("nadel")[0].kind == akPlaceholder
    doAssert pendingSearchQuery.len == 0
    lastSearchQuery = ""
    lastSearchHits = SearchHits()

block vim_mode_keeps_the_command_bar_open:
  resetSearchState()
  ctx.config.vimMode = true
  ctx.shortcuts = @[Shortcut(prefix: "g", label: "Google", base: "u{query}", mode: smUrl)]
  ctx.vim = VimCommandState()
  ## Enter in the bar takes the selected row, not the first one.
  openVimCommand(":")
  moveSelectionBy(4)
  executeVimCommand()
  doAssert ctx.vim.active
  doAssert (ctx.vim.prefix, ctx.vim.line.text) == (":", "g ")
  doAssert ctx.vim.line.cursor == 2
  doAssert ctx.input.text == ":g "
  ## Also when the row is picked with the bar closed.
  ctx.vim = VimCommandState()
  discard search(":")
  activateCurrentSelection()
  doAssert ctx.vim.active and ctx.input.text == ":t "
  endThemePreviewSession(false)
  ctx.vim = VimCommandState()
  ctx.config.vimMode = false
  resetSearchState()
  discard search("")

block confirm_asks_before_running:
  resetSearchState()
  ctx.shortcuts = @[Shortcut(label: "Shutdown", base: "systemctl poweroff",
      mode: smShell, group: "sys", confirm: true)]
  ctx.groupQueryModes["sys"] = gqmFilter
  ctx.dryRunMode = true
  ctx.shouldExit = false
  for query in [":sys", "shut"]:
    let before = search(query)
    activateCurrentSelection()
    doAssert rowNames() == @["Cancel", "Yes: " & before[0]]
    doAssert ctx.selectedIndex == 0 and not ctx.shouldExit
    activateCurrentSelection()
    doAssert rowNames() == before and not ctx.shouldExit
  activateCurrentSelection()
  doAssert ctx.actions[1].spans == @[(5, 4)]
  doAssert search("shu") == @["Shutdown · :sys"]
  activateCurrentSelection()
  moveSelectionBy(1)
  doAssert not ctx.shouldExit
  activateCurrentSelection() # prints the command (dry run)
  doAssert ctx.shouldExit
  ctx.shouldExit = false
  ctx.dryRunMode = false
  resetSearchState()
  discard search("")

block confirmed_stay_open_action_returns_to_the_list:
  resetSearchState()
  ctx.shortcuts = @[Shortcut(prefix: "x", label: "Noop", base: "true",
      mode: smShell, runMode: pamSpawn, stayOpen: true, confirm: true)]
  ctx.shouldExit = false
  discard search(":x")
  activateCurrentSelection()
  moveSelectionBy(1)
  activateCurrentSelection()
  doAssert rowNames() == @["Noop"] and not ctx.shouldExit
  resetSearchState()
  discard search("")

block leaving_a_confirmation_returns_to_its_row:
  resetSearchState()
  ctx.shouldExit = false
  for label in ["One", "Two", "Three"]:
    ctx.shortcuts.add Shortcut(label: label, base: "true", mode: smShell,
        runMode: pamSpawn, stayOpen: true, group: "sys", confirm: true)
  ctx.groupQueryModes["sys"] = gqmFilter
  for answer in 0..1: # Cancel, then Yes on an action that stays open
    discard search(":sys")
    moveSelectionBy(2)
    let picked = ctx.actions[2].label
    activateCurrentSelection()
    doAssert confirming() and ctx.selectedIndex == 0
    moveSelectionBy(answer)
    activateCurrentSelection()
    doAssert ctx.selectedIndex == 2 and ctx.actions[2].label == picked
  resetSearchState()
  discard search("")

block capped_file_search_is_not_narrowed:
  ## A longer query must ask the finder again when the shorter one was cut off.
  if fileSearchAvailable():
    resetSearchState()
    searchCache.clear()
    let dir = getTempDir() / "nimlaunch-capped-test"
    createDir(dir)
    writeFile(dir / "needle-1", "")
    defer:
      stopSearchWorker()
      pendingSearchQuery.setLen(0)
      pendingSearchGeneration = 0
      lastSearchQuery = ""
      lastSearchHits = SearchHits()
      removeDir(dir)
    ctx.lastInputChangeMs = -SearchDebounceMs
    for capped in [false, true]:
      lastSearchQuery = "needle"
      lastSearchHits = SearchHits(paths: @[dir / "needle-1"], capped: capped)
      let rows = buildSearchActions("needle-1")
      doAssert (rows[0].kind == akPlaceholder) == capped

block finder_cap_counts_dropped_lines:
  ## Broken links are not listed but still use up the finder's limit.
  if findExe("fd").len > 0:
    let root = getTempDir() / "nimlaunch-cap-count-test"
    let oldHome = getEnv("HOME")
    removeDir(root)
    createDir(root)
    defer:
      stopSearchWorker()
      putEnv("HOME", oldHome)
      removeDir(root)
    putEnv("HOME", root)
    for i in 0..<SearchFdCap:
      createSymlink("missing", root / "needle-" & $i)
    discard requestFileSearch("needle")
    var response: SearchResponse
    for _ in 0..<500:
      if pollFileSearch(response):
        break
      sleep(10)
    doAssert response.complete
    doAssert response.hits.capped and response.hits.paths.len == 0

proc withStateDirs(body: proc (stateDirPath, cacheDirPath: string)) =
  ## Run `body` with empty, private XDG state and cache directories.
  let root = getTempDir() / "nimlaunch-usage-test"
  let oldStateHome = getEnv("XDG_STATE_HOME")
  let oldCacheHome = getEnv("XDG_CACHE_HOME")
  removeDir(root)
  putEnv("XDG_STATE_HOME", root / "state")
  putEnv("XDG_CACHE_HOME", root / "cache")
  createDir(cacheDir())
  try:
    body(stateDir(), cacheDir())
  finally:
    putEnv("XDG_STATE_HOME", oldStateHome)
    putEnv("XDG_CACHE_HOME", oldCacheHome)
    removeDir(root)

block usage_frequency_fades_by_the_month:
  resetSearchState()
  const Month = 2_592_000'i64
  const Now = 100 * Month
  proc boost(age: int64): int =
    ctx.appUsage["app"] = AppUsage(launchCount: 50, lastLaunched: Now - age)
    usageBoost("app", Now)
  doAssert boost(0) == 600 + 320
  doAssert boost(Month - 1) == 600 + 40
  doAssert boost(Month) == 300
  doAssert boost(2 * Month) == 150
  doAssert boost(99 * Month) == 0
  ctx.appUsage.clear()

block recent_apps_follow_last_launch:
  resetSearchState()
  withStateDirs(proc (state, cache: string) =
    var stats: Table[string, AppUsage]
    for i in 1 .. 12:
      stats["app" & $(i + 10)] = AppUsage(launchCount: 1, lastLaunched: i)
    stats["tie-b"] = AppUsage(launchCount: 1, lastLaunched: 100)
    stats["tie-a"] = AppUsage(launchCount: 1, lastLaunched: 100)
    stats["never"] = AppUsage(launchCount: 1)
    createDir(state)
    writeFile(state / "usage.json", $ %stats)
    loadUsage()
    doAssert ctx.recentApps.len == maxRecent
    doAssert ctx.recentApps[0 .. 3] == @["tie-a", "tie-b", "app22", "app21"]
    recordAppLaunch(DesktopApp(desktopId: "app11"))
    doAssert ctx.recentApps.len == maxRecent
    doAssert ctx.recentApps[0 .. 1] == @["app11", "tie-a"]
    loadUsage()
    doAssert ctx.recentApps[0] == "app11"
    doAssert not fileExists(state / "recent.json")
    doAssert toSeq(walkDir(state, relative = true)).mapIt(it.path) ==
        @["usage.json"]
  )
  resetSearchState()

block usage_moves_from_cache_to_state:
  resetSearchState()
  withStateDirs(proc (state, cache: string) =
    let old = $ %{"old": AppUsage(launchCount: 2, lastLaunched: 5)}.toTable
    writeFile(cache / "usage.json", old)
    loadUsage()
    doAssert ctx.recentApps == @["old"]
    recordAppLaunch(DesktopApp(desktopId: "new"))
    doAssert readFile(cache / "usage.json") == old
    loadUsage()
    doAssert ctx.appUsage.len == 2
    ## Once written, the new file wins over the old one.
    writeFile(state / "usage.json",
        $ %{"only": AppUsage(launchCount: 1, lastLaunched: 9)}.toTable)
    loadUsage()
    doAssert ctx.recentApps == @["only"]
  )
  resetSearchState()

block vim_enter_runs_the_row_picked_with_arrows:
  let saved = ctx
  ctx.config.vimMode = true
  ctx.dmenuMode = false
  ctx.dryRunMode = true
  ctx.shouldExit = false
  ctx.groupQueryModes = {"g": gqmFilter}.toTable
  ctx.shortcuts = @[
    Shortcut(group: "g", label: "First", base: "one", mode: smShell, stayOpen: true),
    Shortcut(group: "g", label: "Second", base: "two", mode: smShell, confirm: true)]
  openVimCommand(":g")
  moveSelectionBy(1)
  executeVimCommand()
  ## Only the second entry asks for confirmation.
  doAssert confirming() and ctx.actions[1].exec == "two"
  doAssert not ctx.shouldExit
  ctx = saved
