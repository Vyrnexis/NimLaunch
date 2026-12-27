## actions.nim — command parsing and the row builders behind the result list.

import std/[os, strutils, tables, sets, uri, algorithm, heapqueue, times]
from std/unicode import toLower
import ./[state, parser, gui, utils, paths, fuzzy, usage, search]

const
  DefaultAppSearchCap = 200
  ## Generic-name and keyword hits score in a band between Name acronym matches
  ## (at most 4250) and Name substring matches (at least 5250): they rank below
  ## any Name match at substring tier or better but above fuzzy Name matches.
  SecondaryBase = 4400
  SecondaryTierStep = 200

## The :s search that is waiting for its worker response.
var
  pendingSearchQuery* = ""
  pendingSearchGeneration* = 0

proc pickIcon(app: DesktopApp): string =
  ## Choose an icon name for a DesktopApp: its explicit icon, else the base exec.
  if app.icon.len > 0:
    return app.icon
  parser.getBaseExec(app.exec).toLowerAscii

proc pickDesktopActionIcon(app: DesktopApp; action: DesktopEntryAction): string =
  ## Select the icon for a desktop secondary action or fallback to the app icon.
  if action.icon.len > 0:
    return action.icon
  pickIcon(app)

proc addDesktopActionRows(rows: var seq[Action]; appIndex: int;
    spans: seq[(int, int)]) =
  ## Append desktop action rows for ctx.allApps[appIndex] to the action list.
  ## The labels start with the app name, so its match spans stay valid.
  for desktopAction in ctx.allApps[appIndex].desktopActions:
    let iconName =
      if ctx.config.showIcons:
        pickDesktopActionIcon(ctx.allApps[appIndex], desktopAction)
      else: ""
    rows.add Action(
      kind: akAppAction,
      label: ctx.allApps[appIndex].name & " · " & desktopAction.name,
      exec: desktopAction.exec,
      appIndex: appIndex,
      iconName: iconName,
      desktopName: desktopAction.name,
      desktopIcon: desktopAction.icon,
      spans: spans
    )

# ── Command parsing / action helpers ───────────────────────────────────
type ParsedCommand* = object
  kind*: CmdKind
  rest*: string ## input after the command word, or the whole input for ckNone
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
    for (name, kind) in BuiltinCommands:
      if norm == name:
        return ParsedCommand(kind: kind, rest: rest)
    for i, sc in ctx.shortcuts:
      if sc.prefix.len == 0:
        continue
      if norm == sc.prefix:
        return ParsedCommand(kind: ckShortcut, rest: rest, shortcutIndex: i)
    if ctx.groupQueryModes.hasKey(norm):
      return ParsedCommand(kind: ckGroup, rest: rest, group: norm)
    return ParsedCommand(kind: ckNone, rest: inputText)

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
    result = substituteQuery(sc.base, quoteShell(query))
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
      return @[Action(kind: akPlaceholder, label: "Enter a query", exec: "")]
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

proc buildRunActions*(rest: string): seq[Action] =
  ## Return metadata for :r or ! commands.
  if rest.len == 0:
    return @[Action(kind: akPlaceholder, label: "Run: enter a command", exec: "")]
  const prefix = "Run: "
  @[Action(kind: akRun, label: prefix & rest, exec: rest, iconName: "",
      spans: @[(prefix.len, rest.len)])]

proc scoreSearchCandidate*(query: string; queryLower: string; fileName: string;
                           path: string; homeDir: string; homeDepth: int): int =
  ## Score a file-search hit; `homeDir` must not end with a slash.
  let inHome = homeDir.len > 0 and path.startsWith(homeDir & "/")
  var score = fuzzyScore(queryLower, fileName, "")
  case matchTier(score)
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
      if fileName.len > 0 and fileName[0] == '.':
        score += 4_000
  else:
    score -= 2_000

  score

proc narrowSearchPaths*(paths: seq[string]; queryLower: string): seq[string] =
  ## Keep paths whose full lowercased path contains the query: a superset
  ## filter for a query that extends the one `paths` was found for.
  for path in paths:
    if queryLower in toLower(path):
      result.add path

proc buildSearchActions*(rest: string): seq[Action] =
  ## File search via :s — respects debounce and reuses cached results.
  if not fileSearchAvailable():
    return @[Action(kind: akPlaceholder, label: "File search needs fd or locate",
        exec: "")]
  if rest.len < 2:
    return @[Action(kind: akPlaceholder, label: "Type at least 2 characters",
        exec: "")]
  let sinceEdit = gui.nowMs() - ctx.lastInputChangeMs
  if sinceEdit < SearchDebounceMs:
    return @[Action(kind: akPlaceholder, label: "Searching…", exec: "")]

  gui.notifyStatus("Searching…", 1200)
  let restLower = toLower(rest)

  var paths: seq[string]
  if lastSearchQuery.len > 0 and rest.len >= lastSearchQuery.len and
     rest.startsWith(lastSearchQuery) and lastSearchResults.len > 0 and
     lastSearchResults.len < SearchFdCap:
    paths = narrowSearchPaths(lastSearchResults, restLower)
  elif getCachedSearchResults(rest, paths):
    discard
  else:
    if pendingSearchQuery != rest:
      let generation = requestFileSearch(rest)
      if generation > 0:
        pendingSearchQuery = rest
        pendingSearchGeneration = generation
    return @[Action(kind: akPlaceholder, label: "Searching…", exec: "")]

  lastSearchQuery = rest
  lastSearchResults = paths

  let homeDir = homeDirNoSlash()
  let homeDepth = homeDir.count('/')
  var topScores = initHeapQueue[(int, string)]()
  let showCap = max(ctx.config.maxVisibleItems, 40)
  let queryLower = restLower

  for idx in 0 ..< paths.len:
    let path = paths[idx]
    let fileName = path.extractFilename
    let score = scoreSearchCandidate(rest, queryLower, fileName, path, homeDir, homeDepth)
    push(topScores, (score, path))
    if topScores.len > showCap: discard pop(topScores)

  var ranked: seq[(int, string)] = @[]
  while topScores.len > 0: ranked.add pop(topScores)
  ranked.reverse()

  for it in ranked:
    let path = it[1]
    let fileName = path.extractFilename
    let directory = os.parentDir(path)
    let pretty = fileName & " — " & shortenPath(directory)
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
  let query = rest
  if query.len == 0:
    result = newSeqOfCap[Action](ctx.dmenuItems.len)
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
  ## Name matches carry highlight spans. Generic-name and keyword hits (no
  ## spans) only count at substring tier or better and rank in the secondary
  ## band, ordered by their own tier. They beat a weaker (fuzzy) Name match.
  result = fuzzyMatch(queryLower, app.name, app.nameLower, spans)
  if matchTier(result) < mtSubstring:
    var best = fuzzyScore(queryLower, app.genericName, app.genericLower,
        mtSubstring)
    for i, keyword in app.keywords:
      let lower = if i < app.keywordsLower.len: app.keywordsLower[i] else: ""
      best = max(best, fuzzyScore(queryLower, keyword, lower, mtSubstring))
    let secondary = secondaryScore(best)
    if secondary > result:
      result = secondary
      spans.setLen(0)

proc buildDefaultActions*(rest: string; defaultIndex: var int): seq[Action] =
  ## Default launcher view — MRU when empty, fuzzy search otherwise.
  defaultIndex = 0
  if rest.len == 0:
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
    var top = initHeapQueue[(int, int)]()
    let limit = max(DefaultAppSearchCap, ctx.config.maxVisibleItems * 8)
    let queryLower = toLower(rest)
    let nowSec = epochTime().int64
    var spans: seq[(int, int)] = @[]
    for i, app in ctx.allApps:
      let s = scoreApp(app, queryLower, spans)
      if s != NoMatch:
        let key = appIdentity(app)
        push(top, (s + recentBoost(key) + usageBoost(key, nowSec), i))
        if top.len > limit: discard pop(top)
    var ranked: seq[(int, int)] = @[]
    while top.len > 0: ranked.add pop(top)
    ranked.sort(proc(a, b: (int, int)): int =
      result = cmp(b[0], a[0])
      if result == 0: result = cmpIgnoreCase(ctx.allApps[a[1]].name, ctx.allApps[b[1]].name)
    )
    for item in ranked:
      let i = item[1]
      let iconName = if ctx.config.showIcons: pickIcon(ctx.allApps[i]) else: ""
      var rowSpans: seq[(int, int)] = @[]
      discard scoreApp(ctx.allApps[i], queryLower, rowSpans)
      result.add Action(kind: akApp, label: ctx.allApps[i].name,
          exec: ctx.allApps[i].exec, appIndex: i, iconName: iconName,
          spans: rowSpans)
      let appLower = ctx.allApps[i].nameLower
      if ctx.allApps[i].desktopActions.len > 0 and (appLower == queryLower or
          appLower.startsWith(queryLower)):
        addDesktopActionRows(result, i, rowSpans)

  if result.len == 0:
    result.add Action(kind: akPlaceholder, label: "No applications found", exec: "")
