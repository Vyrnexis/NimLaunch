## search.nim — file search helpers and shared constants.

import std/[os, strutils, osproc, streams, tables, unicode, syncio, atomics, locks, posix]
import sdl3
import ./paths

const
  SearchDebounceMs* = 240 # debounce for :s while typing (unified)
  SearchFdCap* = 4000     # cap external search results from fd/locate
  SearchCacheMax* = 6     # keep a small cache of recent queries

static:
  doAssert SearchCacheMax > 0

type
  SearchHits* = object
    paths*: seq[string]
    capped*: bool ## the finder stopped at SearchFdCap, so matches are missing

var
  lastSearchBuildMs* = 0'i64            ## idle-loop guard to rebuild after debounce
  lastSearchQuery* = ""                 ## cache key for :s queries
  lastSearchHits*: SearchHits            ## its result, for narrowing longer queries
  searchCache*: OrderedTable[string, SearchHits]

type
  SearchRequest = object
    generation: int
    query: string

  SearchResponse* = object
    generation*: int
    query*: string
    hits*: SearchHits
    complete*: bool ## false when the scan was cancelled before finishing

var
  searchRequestChannel: Channel[SearchRequest]
  searchResponseChannel: Channel[SearchResponse]
  searchThread: Thread[void]
  searchThreadStarted = false
  nextSearchGeneration = 0
  latestRequestedGeneration: Atomic[int]
  searchStopping: Atomic[bool]
  finderLock: Lock
  finderPid: int ## pid of the running finder (0 = none), guarded by finderLock

initLock(finderLock)

proc cacheSearchResults*(query: string; hits: SearchHits) =
  if query.len == 0:
    return
  if searchCache.hasKey(query):
    searchCache.del(query)
  searchCache[query] = hits
  if searchCache.len > SearchCacheMax:
    var oldestKey = ""
    for key in searchCache.keys:
      oldestKey = key
      break
    if oldestKey.len > 0:
      searchCache.del(oldestKey)

proc getCachedSearchResults*(query: string; hits: var SearchHits): bool =
  if searchCache.hasKey(query):
    hits = searchCache[query]
    return true
  false

proc shortenPath*(p: string; maxLen = 80): string =
  ## Replace $HOME with ~, and ellipsize the middle if too long.
  var s = p
  let home = homeDirNoSlash()
  if home.len > 0 and s.startsWith(home & "/"): s = "~" & s[home.len .. ^1]
  if s.runeLen <= maxLen: return s
  let keep = maxLen div 2 - 2
  if keep <= 0: return s
  result = s.runeSubStr(0, keep) & "…" &
      s.runeSubStr(s.runeLen - keep, keep)

## Return true when a worker result is obsolete or shutdown has started.
proc searchCancelled(generation: int): bool =
  generation > 0 and (searchStopping.load() or
      latestRequestedGeneration.load() > generation)

## Run an external finder, appending existing files and directories to `hits`
## (capped at SearchFdCap, without the trailing "/" that fd puts on directories).
## Returns true when the search is finished: the finder succeeded or was cancelled
## (`hits` keeps whatever was collected). On failure it warns, clears `hits`
## and returns false so the caller can try the next strategy.
proc runFinder(exe: string; args: seq[string]; label: string; generation: int;
    hits: var SearchHits): bool =
  let p = startProcess(exe, args = args, options = {poUsePath, poStdErrToStdOut})
  defer: close(p)
  withLock finderLock:
    finderPid = p.processID
  ## The pid stays registered only while the child is unreaped, so a stop
  ## signal can never reach a recycled pid.
  proc unregister() =
    withLock finderLock:
      finderPid = 0
  defer: unregister() # runs before close(p), also when an exception escapes
  var line = ""
  var lineCount = 0
  var diagnostics: seq[string] = @[]
  while not searchCancelled(generation) and p.outputStream.readLine(line):
    inc lineCount
    ## Callers take the file name of a path, which is empty after a final "/".
    if line.len > 1 and line[^1] == '/':
      line.setLen(line.len - 1)
    if line.len > 0 and hits.paths.len < SearchFdCap and
        (fileExists(line) or dirExists(line)):
      hits.paths.add(line)
    elif line.len > 0 and diagnostics.len < 8:
      diagnostics.add(line)
  unregister()
  ## Lines, not kept paths: broken links and stale entries count for the finder.
  hits.capped = lineCount >= SearchFdCap
  if searchCancelled(generation):
    terminate(p)
    discard p.waitForExit()
    return true
  if p.waitForExit() == 0:
    return true
  for message in diagnostics:
    stderr.writeLine label & " warning: " & message
  hits = SearchHits()

var
  fdExe {.threadvar.}, locateExe {.threadvar.}: string
  fileSearchChecked {.threadvar.}: bool

## True when `fd` or `locate` is installed; looked up once per thread on first call.
proc fileSearchAvailable*(): bool =
  if not fileSearchChecked:
    fdExe = findExe("fd")
    locateExe = findExe("locate")
    fileSearchChecked = true
  fdExe.len > 0 or locateExe.len > 0

## Search for files and folders whose name contains `query`, with `fd`, else
## `locate` (DB backed, may be stale).
## Returns nothing when neither is installed.
proc scanFilesFastInternal(query: string; generation: int): SearchHits =
  if not fileSearchAvailable():
    return
  try:
    if fdExe.len > 0:
      ## Hidden and git-ignored files are wanted; the excluded directories
      ## would only bury them in noise.
      let args = @[
        "-i", "--type", "f", "--type", "d", "--type", "l",
        "--hidden", "--no-ignore-vcs",
        "--exclude", ".git", "--exclude", ".cache",
        "--exclude", "node_modules", "--exclude", "Trash",
        "--absolute-path",
        "--color", "never",
        "--max-results", $SearchFdCap,
        "--fixed-strings",
        "--", query, getHomeDir()
      ]
      if runFinder(fdExe, args, "fd", generation, result):
        return

    if locateExe.len > 0:
      ## -b matches the file name only, as fd does; -e leaves out deleted files.
      let args = @["-i", "-b", "-e", "-l", $SearchFdCap, "--", query]
      discard runFinder(locateExe, args, "locate", generation, result)
  except CatchableError as e:
    stderr.writeLine "scanFilesFast warning: " & $e.name & ": " & e.msg

## Process file searches away from the SDL event loop.
proc searchWorker() {.thread.} =
  while true:
    let request = searchRequestChannel.recv()
    if request.generation < 0:
      break
    let hits = scanFilesFastInternal(request.query, request.generation)
    searchResponseChannel.send(SearchResponse(
      generation: request.generation,
      query: request.query,
      hits: hits,
      complete: not searchCancelled(request.generation)))
    ## Wake the SDL event loop so it polls the response promptly.
    var evt = Event(`type`: EVENT_USER)
    discard pushEvent(evt)

## Start the background file-search worker once.
proc startSearchWorker*() =
  if searchThreadStarted:
    return
  searchRequestChannel.open(1)
  searchResponseChannel.open()
  searchStopping.store(false)
  createThread(searchThread, searchWorker)
  searchThreadStarted = true

## Stop and join the background file-search worker.
proc stopSearchWorker*() =
  if not searchThreadStarted:
    return
  searchStopping.store(true)
  discard searchRequestChannel.tryRecv()
  searchRequestChannel.send(SearchRequest(generation: -1))
  ## Interrupt a running finder so the worker returns promptly.
  withLock finderLock:
    if finderPid > 0:
      discard kill(Pid(finderPid), SIGTERM)
  joinThread(searchThread)
  searchRequestChannel.close()
  searchResponseChannel.close()
  searchThreadStarted = false
  searchStopping.store(false)

## Queue a search if the single pending slot is available.
proc requestFileSearch*(query: string): int =
  if not searchThreadStarted:
    startSearchWorker()
  let request = SearchRequest(generation: nextSearchGeneration + 1, query: query)
  if searchRequestChannel.trySend(request):
    nextSearchGeneration = request.generation
    latestRequestedGeneration.store(request.generation)
    return request.generation
  0

## Receive one completed file search without blocking.
proc pollFileSearch*(response: var SearchResponse): bool =
  if not searchThreadStarted:
    return false
  let received = searchResponseChannel.tryRecv()
  if not received.dataAvailable:
    return false
  response = received.msg
  true
