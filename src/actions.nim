## actions.nim — command parsing and the row builders behind the result list.

import std/[os, strutils, tables, sets, uri, algorithm, heapqueue, times]
from std/unicode import toLower, runeLen
import ./[state, gui, utils, paths, fuzzy, usage, search]

const
  DefaultAppSearchCap = 200
  ## Generic-name and keyword hits score in a band between Name acronym matches
  ## (at most 4250) and Name substring matches (at least 5250): they rank below
  ## any Name match at substring tier or better but above fuzzy Name matches.
  SecondaryBase = 4400
  SecondaryTierStep = 200
  ## Shortest query that brings up desktop actions and the user's commands:
  ## shorter ones would flood the app list with them.
  MinExtrasQuery = 3
  ## A desktop action found by its own name ranks like a word-boundary hit.
  ActionScore = SecondaryBase + 2 * SecondaryTierStep
  ## A command row sits this far under its tier so that it stays below app
  ## secondary hits of that tier, whose in-tier adjustment is at most ±125.
  CommandPenalty = 130
  ActionSeparator = " · "
  CommandSeparator = "  — "
  BuiltinDescriptions = {"t": "Themes", "s": "Search files",
      "c": "Config files", "r": "Run a command"}

## The :s search that is waiting for its worker response.
var
  pendingSearchQuery* = ""
  pendingSearchGeneration* = 0

proc pickIcon(app: DesktopApp): string =
  ## Choose an icon name for a DesktopApp: its explicit icon, else the base exec.
  if app.icon.len > 0:
    return app.icon
  app.execName

proc pickDesktopActionIcon(app: DesktopApp; action: DesktopEntryAction): string =
  ## Select the icon for a desktop secondary action or fallback to the app icon.
  if action.icon.len > 0:
    return action.icon
  pickIcon(app)

proc desktopActionRow(appIndex: int; desktopAction: DesktopEntryAction;
    spans: seq[(int, int)]): Action =
  let iconName =
    if ctx.config.showIcons:
      pickDesktopActionIcon(ctx.allApps[appIndex], desktopAction)
    else: ""
  Action(
    kind: akAppAction,
    label: ctx.allApps[appIndex].name & ActionSeparator & desktopAction.name,
    exec: desktopAction.exec,
    appIndex: appIndex,
    iconName: iconName,
    desktopName: desktopAction.name,
    desktopIcon: desktopAction.icon,
    spans: spans
  )

proc addDesktopActionRows(rows: var seq[Action]; appIndex: int;
    spans: seq[(int, int)]) =
  ## Append desktop action rows for ctx.allApps[appIndex] to the action list.
  ## The labels start with the app name, so its match spans stay valid.
  for desktopAction in ctx.allApps[appIndex].desktopActions:
    rows.add desktopActionRow(appIndex, desktopAction, spans)

# ── Command parsing / action helpers ───────────────────────────────────
type ParsedCommand* = object
  kind*: CmdKind
  rest*: string ## input after the command word, or the whole input for ckNone
  bareWord*: string ## a known `:` command with no space after it yet, else ""
  shortcutIndex*: int = -1 ## index into ctx.shortcuts for ckShortcut
  group*: string ## group name for ckGroup

proc parseCommand*(inputText: string): ParsedCommand =
  ## Split *inputText* into the command it selects and that command's argument.
  if inputText.len > 0 and inputText[0] == ':':
    var body = inputText[1 .. ^1]
    var rest = ""
    let sep = body.find({' ', '\t'})
    var keyword = body
    if sep >= 0:
      keyword = body[0 ..< sep]
      rest = body[sep + 1 .. ^1].strip()
    else:
      rest = ""
    let norm = normalizePrefix(keyword)
    let bareWord = if sep < 0: norm else: ""
    for (name, kind) in BuiltinCommands:
      if norm == name:
        return ParsedCommand(kind: kind, rest: rest, bareWord: bareWord)
    for i, sc in ctx.shortcuts:
      if sc.prefix.len == 0:
        continue
      if norm == sc.prefix:
        return ParsedCommand(kind: ckShortcut, rest: rest, bareWord: bareWord,
            shortcutIndex: i)
    if ctx.groupQueryModes.hasKey(norm):
      return ParsedCommand(kind: ckGroup, rest: rest, bareWord: bareWord,
          group: norm)
    ## Text after an unknown word stays in the search: `:shut x` must not offer
    ## `:shutdown`, which would run at once.
    return ParsedCommand(kind: ckCommands,
        rest: if rest.len > 0: norm & " " & rest else: norm)

  if inputText.startsWith("!"):
    return ParsedCommand(kind: ckRun, rest: inputText[1 .. ^1].strip())
  ParsedCommand(kind: ckNone, rest: inputText)

# ── Shortcut helpers ────────────────────────────────────────────────────
proc substituteQuery(pattern, value: string): string =
  ## Replace `{query}` placeholder or append value if absent.
  if pattern.contains("{query}"):
    result = pattern.replace("{query}", value)
  else:
    result = pattern & value

proc shortcutLabel(sc: Shortcut; query: string): string =
  ## Compose UI label for a shortcut result. Preserve user-provided spacing
  ## but inject a single space when the label doesn't already end with one.
  if sc.label.len == 0:
    return query

  if query.len == 0:
    return sc.label

  result = sc.label
  let last = sc.label[^1]
  if not last.isSpaceAscii():
    result.add ' '
  result.add query

proc endsOpen(base: string): bool =
  ## A trailing space or "=" means `base` expects text to be appended.
  base.len > 0 and base[^1] in Whitespace + {'='}

proc shortcutExec(sc: Shortcut; query: string): string =
  ## Build the execution string for a shortcut before mode-specific handling.
  ## Without a placeholder there is nothing to append for an empty query; a
  ## quoted empty string would even break bases ending in `done` or `)`.
  if query.len == 0 and "{query}" notin sc.base:
    return sc.base
  case sc.mode
  of smUrl:
    ## "+" means a space only in form data, not in URL paths.
    result = substituteQuery(sc.base, encodeUrl(query, usePlus = false))
  of smShell:
    ## Text after a complete command is an argument; without the space it would
    ## become part of the last word.
    let glue = if "{query}" in sc.base or endsOpen(sc.base): "" else: " "
    result = substituteQuery(sc.base & glue, quoteShell(query))
  of smFile:
    result = substituteQuery(sc.base, query)

proc shortcutAction(sc: Shortcut; label, exec: string;
    spans: seq[(int, int)] = @[]): Action =
  ## Build a shortcut result row carrying the shortcut's launch settings.
  Action(kind: akShortcut,
         label: label,
         exec: exec,
         iconName: "",
         shortcutMode: sc.mode,
         powerMode: sc.runMode,
         stayOpen: sc.stayOpen,
         confirm: sc.confirm,
         spans: spans)

proc labelSpans(queryLower, label: string): seq[(int, int)] =
  ## Highlight ranges of a label for the lowercased query.
  discard fuzzyMatch(queryLower, label, "", result)

proc querySpans(label, query: string): seq[(int, int)] =
  ## Highlight the typed query when it is the tail of a pass-through label.
  if query.len > 0 and label.len >= query.len and label.endsWith(query):
    result.add (label.len - query.len, query.len)

proc byScoreThenIndex(a, b: (int, int)): int =
  result = cmp(b[0], a[0])
  if result == 0:
    result = cmp(a[1], b[1])

template rankByLabel(count: int; queryLower: string; minTier: MatchTier;
    labelExpr: untyped): seq[int] =
  ## Indices 0 ..< count whose label (an expression using `idx`) matches the
  ## query at `minTier` or better, best match first and ties in list order.
  block:
    var scored: seq[(int, int)] = @[]
    for idx {.inject.} in 0 ..< count:
      let score = fuzzyScore(queryLower, labelExpr, "", minTier)
      if score != NoMatch:
        scored.add (score, idx)
    scored.sort(byScoreThenIndex)
    var order: seq[int] = @[]
    for item in scored:
      order.add item[1]
    order

proc buildThemeActions*(rest: string; defaultIndex: var int): seq[Action] =
  ## Build theme selection rows; with an empty query remember the active row.
  defaultIndex = 0
  let ql = toLower(rest)
  let currentThemeLower = ctx.config.themeName.toLowerAscii
  var order: seq[int] = @[]
  if ql.len == 0:
    for i in 0 ..< ctx.themeList.len:
      order.add i
  else:
    order = rankByLabel(ctx.themeList.len, ql, mtSubsequence,
        ctx.themeList[idx].name)
  for row, i in order:
    let name = ctx.themeList[i].name
    result.add Action(kind: akTheme, label: name, exec: name, iconName: "",
        spans: labelSpans(ql, name))
    if ql.len == 0 and name.toLowerAscii == currentThemeLower:
      defaultIndex = row
  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No matching themes", exec: "")

# ── ~/.config discovery ──
proc loadConfigFiles() =
  ## Build the cached ~/.config file list once per run.
  ctx.configFilesCache.setLen(0)
  let base = userConfigHome()
  try:
    for path in walkDirDepth(base, maxDepth = 2, yieldFilter = {pcFile}):
      ctx.configFilesCache.add path.relativePath(base)
    ctx.configFilesCache.sort()
    ctx.configFilesLoaded = true
  except CatchableError as e:
    ctx.configFilesLoaded = false
    echo "loadConfigFiles warning: ", e.name, " ", e.msg

proc buildConfigActions*(rest: string): seq[Action] =
  ## Build configuration file results under ~/.config.
  if not ctx.configFilesLoaded:
    loadConfigFiles()
  let ql = toLower(rest)
  let base = userConfigHome()
  proc row(rel: string; spans: seq[(int, int)]): Action =
    Action(kind: akConfig, label: rel, exec: base / rel, iconName: "",
        spans: spans)
  if ql.len == 0:
    for rel in ctx.configFilesCache:
      result.add row(rel, @[])
  else:
    ## Large list: skip the loosest tiers (subsequence, typo) to limit noise.
    ## The filename is scored on its own too, so that a hit in it is not
    ## ranked by the length of the directories in front of it.
    var scored: seq[(int, int)] = @[]
    var nameWon = newSeq[bool](ctx.configFilesCache.len)
    for i, rel in ctx.configFilesCache:
      let pathScore = fuzzyScore(ql, rel, "", mtAcronym)
      let nameScore = fuzzyScore(ql, rel.extractFilename, "", mtAcronym)
      nameWon[i] = nameScore >= pathScore
      let score = max(pathScore, nameScore)
      if score != NoMatch:
        scored.add (score, i)
    scored.sort(byScoreThenIndex)
    for (_, i) in scored:
      let rel = ctx.configFilesCache[i]
      var spans: seq[(int, int)]
      if nameWon[i]:
        let name = rel.extractFilename
        for (start, length) in labelSpans(ql, name):
          spans.add (start + rel.len - name.len, length)
      else:
        spans = labelSpans(ql, rel)
      result.add row(rel, spans)
  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No matches", exec: "")

proc buildShortcutActions*(rest: string; shortcutIdx: int): seq[Action] =
  ## Resolve a configured shortcut against the current query.
  if shortcutIdx < 0 or shortcutIdx >= ctx.shortcuts.len:
    return @[Action(kind: akPlaceholder, label: "Shortcut not found", exec: "")]
  let sc = ctx.shortcuts[shortcutIdx]
  let label = shortcutLabel(sc, rest)
  @[shortcutAction(sc, label, shortcutExec(sc, rest), querySpans(label, rest))]

proc groupQueryMode(name: string): GroupQueryMode =
  if ctx.groupQueryModes.hasKey(name): ctx.groupQueryModes[name] else: gqmFilter

proc commandText(label: string): string =
  ## A shortcut label without the ": " that leads into a typed query.
  label.strip().strip(leading = false, chars = {':'}).strip()

proc buildGroupActions*(groupName, rest: string): seq[Action] =
  ## Build grouped actions. Query mode controls pass-through vs filter.
  var entries: seq[Shortcut] = @[]
  for sc in ctx.shortcuts:
    if sc.group == groupName:
      entries.add sc
  if entries.len == 0:
    return @[Action(kind: akPlaceholder,
                    label: "No actions in group",
                    exec: "")]

  if groupQueryMode(groupName) == gqmPass:
    if rest.len == 0:
      ## Show what the text will be used for; `exec` is the hint for Enter.
      for sc in entries:
        let text = commandText(sc.label)
        result.add Action(kind: akPlaceholder,
            label: (if text.len > 0: text else: sc.base) & " …",
            exec: "Type some text first")
      return
    for sc in entries:
      let label = shortcutLabel(sc, rest)
      let exec = shortcutExec(sc, rest)
      let safeLabel = if label.len > 0: label else: sc.base
      result.add shortcutAction(sc, safeLabel, exec, querySpans(safeLabel, rest))
    if result.len == 0:
      result.add Action(kind: akPlaceholder, label: "No matches", exec: "")
    return

  let ql = toLower(rest.strip())
  var labels: seq[string] = @[]
  for sc in entries:
    labels.add(if sc.label.len > 0: sc.label else: sc.base)
  var order: seq[int] = @[]
  if ql.len == 0:
    for i in 0 ..< entries.len:
      order.add i
  else:
    order = rankByLabel(labels.len, ql, mtSubsequence, labels[idx])
  for i in order:
    result.add shortcutAction(entries[i], labels[i], shortcutExec(entries[i], ""),
        labelSpans(ql, labels[i]))
  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No matches", exec: "")

# ── Commands: the `:` list and command rows in the normal view ───────────
proc isBuiltin(name: string): bool =
  for (builtin, _) in BuiltinCommands:
    if name == builtin:
      return true

proc prefixIndex(name: string): int =
  ## The shortcut that `:name` selects (the first one wins), or -1.
  for i, sc in ctx.shortcuts:
    if sc.prefix.len > 0 and sc.prefix == name:
      return i
  -1

proc reachable(index: int): bool =
  ## False for a shortcut whose prefix or group parseCommand never reaches.
  let sc = ctx.shortcuts[index]
  if sc.group.len > 0:
    not isBuiltin(sc.group) and prefixIndex(sc.group) < 0
  else:
    not isBuiltin(sc.prefix) and prefixIndex(sc.prefix) == index

proc needsNoArgument(sc: Shortcut): bool =
  sc.base.len > 0 and "{query}" notin sc.base and not endsOpen(sc.base) and
    (sc.group.len == 0 or groupQueryMode(sc.group) != gqmPass)

type CommandEntry = object
  name, description: string
  shortcut: int = -1 ## index of a shortcut that runs without an argument

proc commandEntries(): seq[CommandEntry] =
  ## Everything that can follow `:`, in list order.
  for (name, description) in BuiltinDescriptions:
    result.add CommandEntry(name: name, description: description)
  var groups = initOrderedTable[string, string]()
  for i, sc in ctx.shortcuts:
    if not reachable(i):
      continue
    let text = commandText(sc.label)
    let description = if text.len > 0: text else: sc.base
    if sc.group.len > 0:
      groups.mgetOrPut(sc.group, "").addSep(", ")
      groups[sc.group].add description
    else:
      result.add CommandEntry(name: sc.prefix, description: description,
          shortcut: if needsNoArgument(sc): i else: -1)
  for name, labels in groups:
    result.add CommandEntry(name: name, description: labels)

proc commandListRow(entry: CommandEntry; spans: seq[(int, int)]): Action =
  ## A command that takes text is filled in when picked; the others run at once,
  ## since filling them in would only ask for a second Enter.
  let label = ":" & entry.name & CommandSeparator & entry.description
  if entry.shortcut >= 0:
    let sc = ctx.shortcuts[entry.shortcut]
    shortcutAction(sc, label, shortcutExec(sc, ""), spans)
  else:
    Action(kind: akCommand, label: label, exec: ":" & entry.name, spans: spans)

proc longerCommands*(word: string): seq[Action] =
  ## Commands whose name goes on after `word`, such as `:gh` for "g".
  for entry in commandEntries():
    if entry.name.len > word.len and entry.name.startsWith(word):
      result.add commandListRow(entry, @[(1, word.len)])

proc buildCommandActions*(word: string): seq[Action] =
  ## List the `:` commands whose name starts with `word`, then those whose
  ## description contains it; an empty word lists them all.
  let wordLower = toLower(word)
  var described: seq[Action] = @[]
  for entry in commandEntries():
    var spans: seq[(int, int)] = @[]
    if entry.name.startsWith(wordLower):
      if wordLower.len > 0:
        spans = @[(1, wordLower.len)]
      result.add commandListRow(entry, spans)
    elif fuzzyMatch(wordLower, entry.description, "", spans, mtSubstring) != NoMatch:
      for span in spans.mitems:
        span[0] += 1 + entry.name.len + CommandSeparator.len
      described.add commandListRow(entry, spans)
  result.add described
  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "Unknown command", exec: "")

proc commandScore(queryLower, label: string): int =
  let best = fuzzyScore(queryLower, label, "", mtSubstring)
  if best == NoMatch:
    return NoMatch
  SecondaryBase + (ord(matchTier(best)) - ord(mtSubstring)) *
      SecondaryTierStep - CommandPenalty

proc commandRow(sc: Shortcut; queryLower: string): Action =
  ## Runs exactly as the same entry picked through its prefix or group.
  let text = commandText(sc.label)
  let origin = if sc.group.len > 0: sc.group else: sc.prefix
  shortcutAction(sc, text & ActionSeparator & ":" & origin,
      shortcutExec(sc, ""), labelSpans(queryLower, text))

proc buildRunActions*(rest: string): seq[Action] =
  ## Return metadata for :r or ! commands.
  if rest.len == 0:
    return @[Action(kind: akPlaceholder, label: "Run: enter a command", exec: "")]
  const prefix = "Run: "
  @[Action(kind: akRun, label: prefix & rest, exec: rest, iconName: "",
      spans: @[(prefix.len, rest.len)])]

proc scoreSearchCandidate*(query: string; queryLower: string; fileName: string;
                           path: string; homeDir: string; homeDepth: int): int =
  ## Score a file-search hit; `homeDir` must not end with a slash. NoMatch
  ## when the name does not match, whatever the location.
  var score = fuzzyScore(queryLower, fileName, "")
  if score == NoMatch:
    return NoMatch
  let inHome = homeDir.len > 0 and path.startsWith(homeDir & "/")
  let tier = matchTier(score)
  case tier
  of mtExact:
    score += 12_000
    if inHome: score += 600
  of mtPrefix:
    score += 4_000
    if inHome: score += 400
  else:
    discard

  if inHome:
    score += 800
    let directory = path[0 ..< max(0, path.len - fileName.len)].strip(
        leading = false, chars = {'/'})
    let relativeDepth = max(0, directory.count('/') - homeDepth)
    score -= min(relativeDepth, 10) * 200
    if directory == homeDir:
      score += 5_000
      ## Only for a hit at a word start: a few letters from the middle of
      ## ".bash_history" must not outrank real matches elsewhere.
      if fileName.len > 0 and fileName[0] == '.' and tier >= mtBoundary:
        score += 4_000
  else:
    score -= 2_000

  score

proc narrowSearchPaths*(paths: seq[string]; queryLower: string): seq[string] =
  ## Keep paths whose file name contains the query, which is what a fresh
  ## search matches: valid when it extends the one `paths` was found for.
  for path in paths:
    if queryLower in toLower(path.extractFilename):
      result.add path

proc buildSearchActions*(rest: string): seq[Action] =
  ## File search via :s — respects debounce and reuses cached results.
  if not fileSearchAvailable():
    return @[Action(kind: akPlaceholder, label: "File search needs fd or locate",
        exec: "")]
  if rest.len < 2:
    return @[Action(kind: akPlaceholder, label: "Type at least 2 characters",
        exec: "")]
  let restLower = toLower(rest)

  var hits: SearchHits
  if lastSearchQuery.len > 0 and rest.len >= lastSearchQuery.len and
     rest.startsWith(lastSearchQuery) and lastSearchHits.paths.len > 0 and
     not lastSearchHits.capped:
    hits.paths = narrowSearchPaths(lastSearchHits.paths, restLower)
  elif getCachedSearchResults(rest, hits):
    discard
  else:
    ## Only starting the finder waits for a pause in typing; results at hand are
    ## narrowed at once.
    if gui.nowMs() - ctx.lastInputChangeMs >= SearchDebounceMs and
        pendingSearchQuery != rest:
      let generation = requestFileSearch(rest)
      if generation > 0:
        pendingSearchQuery = rest
        pendingSearchGeneration = generation
    return @[Action(kind: akPlaceholder, label: "Searching…", exec: "")]

  lastSearchBuildMs = gui.nowMs() # no debounced rebuild: it would reset the selection
  lastSearchQuery = rest
  lastSearchHits = hits

  let homeDir = homeDirNoSlash()
  let homeDepth = homeDir.count('/')
  var topScores = initHeapQueue[(int, string)]()
  let showCap = max(ctx.config.maxVisibleItems, 40)
  let queryLower = restLower

  for path in hits.paths:
    let fileName = path.extractFilename
    let score = scoreSearchCandidate(rest, queryLower, fileName, path, homeDir, homeDepth)
    if score == NoMatch:
      continue
    push(topScores, (score, path))
    if topScores.len > showCap: discard pop(topScores)

  var ranked: seq[(int, string)] = @[]
  while topScores.len > 0: ranked.add pop(topScores)
  ranked.reverse()

  for it in ranked:
    let path = it[1]
    let fileName = path.extractFilename
    let directory = os.parentDir(path)
    ## Only the shown rows are asked, so this costs a few stats per rebuild.
    let marker = if dirExists(path): "/" else: ""
    let pretty = fileName & marker & " — " & shortenPath(directory)
    result.add Action(kind: akFile, label: pretty, exec: path, iconName: "",
        spans: labelSpans(queryLower, fileName))

  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No matches", exec: "")

proc parseDmenuLine*(line: string): DmenuItem =
  ## Parse `label\0key\x1fvalue\x1fkey\x1fvalue...` (rofi row options).
  ## Unknown keys are ignored.
  let nullPos = line.find('\0')
  result.label = if nullPos == -1: line else: line[0 ..< nullPos]
  if nullPos != -1:
    let parts = line[nullPos + 1 .. ^1].split('\x1f')
    var i = 0
    while i + 1 < parts.len:
      case parts[i]
      of "icon": result.iconName = parts[i + 1]
      of "meta": result.meta = parts[i + 1]
      of "nonselectable": result.nonselectable = parts[i + 1] == "true"
      else: discard
      i += 2
  result.labelLower = toLower(result.label)
  result.metaLower = toLower(result.meta)

proc secondaryScore(best: int): int =
  ## Rank a substring-or-better hit on secondary text below label matches.
  if best == NoMatch: return NoMatch
  let tier = matchTier(best)
  SecondaryBase + (ord(tier) - ord(mtSubstring)) * SecondaryTierStep +
    (best - TierBase[tier]) div 2

proc parseDmenuInput*(raw: string): seq[DmenuItem] =
  ## Rows of dmenu stdin. Lines end at "\n" or "\r\n" (a lone CR is data).
  ## Blank lines are dropped but still counted in `lineIndex`.
  var index = 0
  for line in raw.split('\n'):
    var text = line
    if text.endsWith('\r'):
      text.setLen(text.len - 1)
    if text.len > 0:
      var item = parseDmenuLine(text)
      item.lineIndex = index
      result.add item
    inc index

proc buildDmenuActions*(rest: string): seq[Action] =
  ## Dmenu mode — filter stdin-provided lines; rows resolve their text via
  ## `dmenuIndex` when accepted.
  if ctx.passwordMode:
    return @[Action(kind: akPlaceholder, label: "Type, then press Enter")]
  let query = rest
  if query.len == 0 or ctx.dmenuInputMode:
    result = newSeqOfCap[Action](ctx.dmenuItems.len + 1)
    ## With --input the typed text is a row of its own and the others stay.
    if query.len > 0:
      result.add Action(kind: akDmenu, label: query, exec: query)
    for i, item in ctx.dmenuItems:
      result.add Action(kind: akDmenu, label: item.label, dmenuIndex: i,
          iconName: item.iconName)
  else:
    var top = initHeapQueue[(int, int)]()
    let limit = max(250, ctx.config.maxVisibleItems * 8)
    let queryLower = toLower(query)
    for i, item in ctx.dmenuItems:
      var s = fuzzyScore(queryLower, item.label, item.labelLower)
      if item.meta.len > 0 and matchTier(s) < mtSubstring:
        s = max(s, secondaryScore(fuzzyScore(queryLower, item.meta,
            item.metaLower, mtSubstring)))
      if s != NoMatch:
        push(top, (s, i))
        if top.len > limit:
          discard pop(top)
    var ranked: seq[(int, int)] = @[]
    while top.len > 0:
      ranked.add pop(top)
    # Using sort here instead of reverse because of the secondary key (item index)
    ranked.sort(byScoreThenIndex)
    for item in ranked:
      let dItem = ctx.dmenuItems[item[1]]
      ## Secondary and label score ranges are disjoint: a different score
      ## means `meta` won, and then the label gets no highlights.
      let spans =
        if fuzzyScore(queryLower, dItem.label, dItem.labelLower) == item[0]:
          labelSpans(queryLower, dItem.label)
        else: @[]
      result.add Action(kind: akDmenu, label: dItem.label, dmenuIndex: item[1],
          iconName: dItem.iconName, spans: spans)

  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No matches", exec: "")

proc scoreApp(app: DesktopApp; queryLower: string;
    spans: var seq[(int, int)]): int =
  ## Name matches carry highlight spans. Generic-name, keyword and program-name
  ## hits (no spans) rank in the secondary band, ordered by their own tier, and
  ## beat a weaker (fuzzy) Name match. The first two count at substring tier or
  ## better, the program name only from a word start.
  result = fuzzyMatch(queryLower, app.name, app.nameLower, spans)
  if matchTier(result) < mtSubstring:
    var best = fuzzyScore(queryLower, app.genericName, app.genericLower,
        mtSubstring)
    for i, keyword in app.keywords:
      let lower = if i < app.keywordsLower.len: app.keywordsLower[i] else: ""
      best = max(best, fuzzyScore(queryLower, keyword, lower, mtSubstring))
    best = max(best, fuzzyScore(queryLower, app.execName, app.execName,
        mtBoundary))
    let secondary = secondaryScore(best)
    if secondary > result:
      result = secondary
      spans.setLen(0)

proc actionMatches(words: seq[string]; appLower: string;
    action: DesktopEntryAction): bool =
  ## Every word occurs in "<app> <action>" and one starts a word of the action.
  ## A word has no whitespace, so it cannot span the two names: they are
  ## searched one by one instead of building that string for every keystroke.
  var startsActionWord = false
  for word in words:
    if word notin appLower and word notin action.nameLower:
      return false
    if not startsActionWord:
      startsActionWord = fuzzyScore(word, action.name, action.nameLower,
          mtBoundary) != NoMatch
  startsActionWord

proc actionWordSpans(words: seq[string]; app: DesktopApp;
    action: DesktopEntryAction): seq[(int, int)] =
  ## Highlight each word in the "App · Action" label: at a word start of the
  ## action if it has one there, else in the app name, else in the action.
  let offset = app.name.len + ActionSeparator.len
  var found: seq[(int, int)] = @[]
  var spans: seq[(int, int)] = @[]
  for word in words:
    var shift = offset
    if fuzzyMatch(word, action.name, action.nameLower, found,
        mtBoundary) == NoMatch:
      if fuzzyMatch(word, app.name, app.nameLower, found,
          mtSubstring) != NoMatch:
        shift = 0
      else:
        discard fuzzyMatch(word, action.name, action.nameLower, found,
            mtSubstring)
    for (start, length) in found:
      spans.add (start + shift, length)
  spans.sort()
  for (start, length) in spans:
    if result.len > 0 and start <= result[^1][0] + result[^1][1]:
      result[^1][1] = max(result[^1][1], start + length - result[^1][0])
    else:
      result.add (start, length)

proc buildDefaultActions*(rest: string; defaultIndex: var int): seq[Action] =
  ## Default launcher view — MRU when empty, fuzzy search otherwise.
  defaultIndex = 0
  let query = rest.strip()
  if query.len == 0:
    ## The table maps identity -> index and is rebuilt per call: this branch
    ## only runs for an empty query, and ctx.allApps may be reassigned.
    var index = initTable[string, int](ctx.allApps.len * 2)
    var nameCounts = initCountTable[string]()
    for i, app in ctx.allApps:
      index[appIdentity(app)] = i
      nameCounts.inc(app.name)

    var seen = initHashSet[int]()
    for recentKey in ctx.recentApps:
      var key = recentKey
      if not index.hasKey(key) and nameCounts[recentKey] == 1:
        for app in ctx.allApps:
          if app.name == recentKey:
            key = appIdentity(app)
            break
      if index.hasKey(key):
        let i = index[key]
        if i notin seen:
          let iconName = if ctx.config.showIcons: pickIcon(ctx.allApps[i]) else: ""
          result.add Action(kind: akApp, label: ctx.allApps[i].name,
              exec: ctx.allApps[i].exec, appIndex: i, iconName: iconName)
          seen.incl i

    ## Compute usage boosts once instead of inside the sort comparator.
    let nowSec = epochTime().int64
    var remaining: seq[(int, int)] = @[]
    for i, app in ctx.allApps:
      if i notin seen:
        remaining.add (usageBoost(appIdentity(app), nowSec), i)
    remaining.sort(proc(a, b: (int, int)): int =
      result = cmp(b[0], a[0])
      if result == 0:
        result = cmpIgnoreCase(ctx.allApps[a[1]].name, ctx.allApps[b[1]].name)
    )
    for (_, i) in remaining:
      let iconName = if ctx.config.showIcons: pickIcon(ctx.allApps[i]) else: ""
      result.add Action(kind: akApp, label: ctx.allApps[i].name,
          exec: ctx.allApps[i].exec, appIndex: i, iconName: iconName)
  else:
    ## One ranking for all row kinds: an app has action -1, a desktop action
    ## has its index within the app, a command has app -1 and action = the
    ## shortcut index.
    var top = initHeapQueue[tuple[score, app, action: int]]()
    let limit = max(DefaultAppSearchCap, ctx.config.maxVisibleItems * 8)
    let queryLower = toLower(query)
    let longEnough = queryLower.runeLen >= MinExtrasQuery
    let words = queryLower.splitWhitespace()
    let nowSec = epochTime().int64
    var spans: seq[(int, int)] = @[]
    template offer(score, app, action: int) =
      push(top, (score, app, action))
      if top.len > limit: discard pop(top)
    template boost(app: DesktopApp): int =
      let key = appIdentity(app)
      recentBoost(key) + usageBoost(key, nowSec)

    for i, app in ctx.allApps:
      let s = scoreApp(app, queryLower, spans)
      if s != NoMatch:
        offer(s + boost(app), i, -1)
      if longEnough:
        for j, action in app.desktopActions:
          if actionMatches(words, app.nameLower, action):
            offer(ActionScore + boost(app), i, j)
    if longEnough:
      for i, sc in ctx.shortcuts:
        if sc.label.len > 0 and needsNoArgument(sc) and reachable(i):
          let s = commandScore(queryLower, commandText(sc.label))
          if s != NoMatch:
            offer(s, -1, i)

    var ranked: seq[tuple[score, app, action: int]] = @[]
    while top.len > 0: ranked.add pop(top)
    ranked.sort(proc(a, b: tuple[score, app, action: int]): int =
      result = cmp(b.score, a.score)
      if result == 0: result = cmp(a.app < 0, b.app < 0)
      if result == 0 and a.app >= 0:
        result = cmpIgnoreCase(ctx.allApps[a.app].name, ctx.allApps[b.app].name)
      if result == 0: result = cmp(a.action, b.action)
    )

    ## All actions of the best app follow it when its name starts with the
    ## query; their own ranked rows are then dropped.
    var expanded = -1
    if longEnough and ranked.len > 0 and ranked[0].app >= 0 and
        ranked[0].action < 0 and
        ctx.allApps[ranked[0].app].nameLower.startsWith(queryLower):
      expanded = ranked[0].app

    for item in ranked:
      let i = item.app
      if i < 0:
        result.add commandRow(ctx.shortcuts[item.action], queryLower)
      elif item.action < 0:
        let iconName = if ctx.config.showIcons: pickIcon(ctx.allApps[i]) else: ""
        var rowSpans: seq[(int, int)] = @[]
        discard scoreApp(ctx.allApps[i], queryLower, rowSpans)
        result.add Action(kind: akApp, label: ctx.allApps[i].name,
            exec: ctx.allApps[i].exec, appIndex: i, iconName: iconName,
            spans: rowSpans)
        if i == expanded:
          addDesktopActionRows(result, i, rowSpans)
      elif i != expanded:
        result.add desktopActionRow(i, ctx.allApps[i].desktopActions[item.action],
            actionWordSpans(words, ctx.allApps[i],
                ctx.allApps[i].desktopActions[item.action]))

  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No applications found", exec: "")
