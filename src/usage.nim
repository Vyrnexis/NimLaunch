## usage.nim — launch history: persistence, recent-app order and score boosts.
##
## `usage.json` is the only file; `ctx.recentApps` is derived from its
## `lastLaunched` times.

import std/[os, json, times, tables, algorithm, syncio]
import ./[state, paths, utils]

## Return the stable desktop identity used by history and usage data.
proc appIdentity*(app: DesktopApp): string =
  if app.desktopId.len > 0:
    return app.desktopId
  if app.desktopFile.len > 0:
    return app.desktopFile
  app.exec

proc recentFromUsage(): seq[string] =
  ## The `maxRecent` last launched keys, newest first; ties go by key so that
  ## the order does not depend on table iteration.
  var launched: seq[(int64, string)] = @[]
  for key, stats in ctx.appUsage:
    if stats.lastLaunched > 0:
      launched.add (stats.lastLaunched, key)
  launched.sort(proc(a, b: (int64, string)): int =
    result = cmp(b[0], a[0])
    if result == 0:
      result = cmp(a[1], b[1])
  )
  for i in 0 ..< min(launched.len, maxRecent):
    result.add launched[i][1]

proc loadUsage*() =
  ## Populate per-app usage stats and the recent apps from disk; log on error.
  ctx.appUsage = initTable[string, AppUsage]()
  let path = stateReadPath("usage.json")
  if fileExists(path):
    try:
      let j = parseJson(readFile(path))
      ctx.appUsage = j.to(Table[string, AppUsage])
    except IOError, OSError, ValueError:
      let e = getCurrentException()
      stderr.writeLine "loadUsage warning: " & path & " (" & $e.name &
          "): " & e.msg
  ctx.recentApps = recentFromUsage()

proc saveUsage*() =
  ## Persist per-app usage stats to disk; log on error.
  let path = stateDir() / "usage.json"
  try:
    writeFileAtomic(path, $ %ctx.appUsage)
  except IOError, OSError:
    let e = getCurrentException()
    stderr.writeLine "saveUsage warning: " & path & " (" & $e.name &
        "): " & e.msg

proc recordAppLaunch*(app: DesktopApp) =
  ## Update MRU ordering and persistent launch stats for an app-like action.
  let key = appIdentity(app)
  if key.len == 0:
    return
  let ri = ctx.recentApps.find(key)
  if ri >= 0:
    ctx.recentApps.delete(ri)
  ctx.recentApps.insert(key, 0)
  if ctx.recentApps.len > maxRecent:
    ctx.recentApps.setLen(maxRecent)
  var stats = ctx.appUsage.getOrDefault(key)
  inc stats.launchCount
  stats.lastLaunched = epochTime().int64
  ctx.appUsage[key] = stats
  saveUsage()

# ── Score boosts ────────────────────────────────────────────────────────
proc recentBoost*(key: string): int =
  ## Small score bonus for recently used apps (first is strongest).
  let idx = ctx.recentApps.find(key)
  if idx >= 0: return max(0, 200 - idx * 40)
  0

proc usageBoost*(key: string; nowSec: int64): int =
  ## Small persistent score layer based on launch frequency and recency.
  ## The frequency part halves for every 30 days without a launch.
  let stats = ctx.appUsage.getOrDefault(key)
  if stats.launchCount <= 0 and stats.lastLaunched <= 0:
    return 0
  let ageSeconds = max(0'i64, nowSec - stats.lastLaunched)
  ## The cap keeps the shift in range; the value is 0 well before it.
  let halvings = int(min(ageSeconds div 2_592_000, 30))
  let frequency = (min(stats.launchCount, 20) * 30) shr halvings
  let recency =
    if ageSeconds < 3_600: 320
    elif ageSeconds < 86_400: 220
    elif ageSeconds < 604_800: 120
    elif ageSeconds < 2_592_000: 40
    else: 0
  frequency + recency
