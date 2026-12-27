## proc_utils.nim — process spawning, terminal selection, and file-opening helpers.

import std/[os, osproc, strutils, syncio, sequtils]
import ./[state, parser]

proc whichExists*(name: string): bool =
  ## True if an executable can be found in $PATH (or is a path that exists).
  if name.len == 0: return false
  if name.contains('/'): return fileExists(name)
  findExe(name).len > 0

proc isTerminalEditor*(exe: string; args: seq[string]): bool =
  ## Editors that draw in the terminal and so are invisible without one.
  case exe.extractFilename
  of "vi", "vim", "nvim", "nano", "micro", "hx", "helix", "kak", "ne", "joe":
    true
  of "emacs":
    "-nw" in args
  else:
    false

proc spawnInTerminal*(args: seq[string]; workingDir = ""): bool

proc tryStart(candidates: seq[(string, seq[string])]): bool =
  ## Attempt to start each (exe, args) pair; return true on first success.
  ## Terminal editors are started inside the user's terminal.
  for (exe, args) in candidates:
    if exe.len == 0: continue
    if isTerminalEditor(exe, args):
      if spawnInTerminal(@[exe] & args):
        return true
      continue
    try:
      discard startProcess(exe, args = args, options = {poDaemon,
          poParentStreams})
      return true
    except CatchableError:
      discard
  false

proc openWithSystem(target: string): bool =
  ## Hand a path or URL to the desktop's default handler.
  tryStart(@[(findExe("xdg-open"), @[target]),
             (findExe("gio"), @["open", target])])

proc openPathWithFallback*(path: string): bool =
  ## Open a file or directory with its default handler, then try common editors.
  let absPath = absolutePath(path.expandTilde())
  if not (fileExists(absPath) or dirExists(absPath)):
    return false

  ## Preferred system openers
  if openWithSystem(absPath):
    return true
  if dirExists(absPath):
    return false

  ## Respect user editor preference
  var envCandidates: seq[(string, seq[string])] = @[]
  for envName in ["VISUAL", "EDITOR"]:
    let ed = getEnv(envName)
    if ed.len == 0:
      continue
    let tokens = tokenize(ed)
    if tokens.len == 0:
      continue
    let head = tokens[0]
    var exePath: string
    if head.contains('/'):
      try:
        exePath = expandFilename(head)
      except OSError:
        continue
      if not fileExists(exePath):
        exePath = ""
    else:
      exePath = findExe(head)
    if exePath.len == 0:
      continue
    var args: seq[string] = @[]
    if tokens.len > 1:
      args = tokens[1 ..< tokens.len]
    args.add absPath
    envCandidates.add((exePath, args))
  if tryStart(envCandidates):
    return true

  ## Fallback shortlist
  var fallbackCandidates: seq[(string, seq[string])] = @[]
  for ed in ["gedit", "kate", "mousepad", "code", "nano", "vi"]:
    let exe = findExe(ed)
    if exe.len > 0:
      fallbackCandidates.add((exe, @[absPath]))
  if tryStart(fallbackCandidates):
    return true

  false

proc chooseTerminal*(): string =
  ## Pick a terminal emulator: prefer ctx.config.terminalExe, then $TERMINAL, then fallbacks.
  if ctx.config.terminalExe.len > 0:
    let tokens = tokenize(ctx.config.terminalExe)
    if tokens.len > 0 and whichExists(tokens[0]):
      return ctx.config.terminalExe
  let envTerm = getEnv("TERMINAL")
  if envTerm.len > 0:
    let tokens = tokenize(envTerm)
    if tokens.len > 0 and whichExists(tokens[0]):
      return envTerm
  for t in fallbackTerms:
    if whichExists(t):
      return t
  "" # headless

proc terminalCommandArgs*(base: string; termArgs, command: seq[string];
                          wezSeparator = false): seq[string] =
  ## Place `command` after the terminal-specific separator for major terminals.
  ## `wezSeparator` adds `--` after `wezterm start` so option-like arguments survive.
  var argv = termArgs
  case base
  of "gnome-terminal", "kgx":
    argv.add "--"
  of "xfce4-terminal":
    argv.add "-x"
  of "wezterm":
    argv = @["start"] & argv
    if wezSeparator:
      argv.add "--"
  else:
    argv.add "-e"
  argv.add command
  argv

proc buildShellCommand*(cmd, shExe: string; hold = false):
    tuple[fullCmd: string; shArgs: seq[string]] =
  ## Run user's command in a group, and add a robust hold prompt when needed.
  ## Grouping prevents suffix binding to pipelines/conditionals.
  let suffix = if hold: "" else:
    "\nprintf '\\n[Press Enter to close]\\n'\nread -r _"
  let fullCmd = "{\n" & cmd & "\n}" & suffix
  let shArgs = if shExe.endsWith("bash"): @["-lc", fullCmd] else: @["-c", fullCmd]
  (fullCmd, shArgs)

proc runCommand*(cmd: string): bool =
  ## Run `cmd` in the user's terminal. Fails gracefully if no terminal is found.
  let bash = findExe("bash")
  let shExe = if bash.len > 0: bash else: "/bin/sh"

  var parts = tokenize(chooseTerminal())
  if parts.len == 0:
    stderr.writeLine "runCommand failed: No terminal emulator configured or found."
    return false

  let exe = parts[0]
  let exePath = findExe(exe)
  if exePath.len == 0:
    stderr.writeLine "runCommand failed: Terminal emulator '" & exe & "' not found."
    return false

  var termArgs = if parts.len > 1: parts[1..^1] else: @[]
  let base = exe.extractFilename()
  ## Terminals started with a "keep open" flag need no hold prompt.
  let hold = termArgs.anyIt(it in ["--hold", "-hold", "--keep-open", "--wait",
      "--noclose", "--stay-open", "--keep", "--keepalive"])
  let (_, shArgs) = buildShellCommand(cmd, shExe, hold)
  let argv = terminalCommandArgs(base, termArgs, @[shExe] & shArgs)
  try:
    discard startProcess(exePath, args = argv,
                         options = {poDaemon, poParentStreams})
    true
  except CatchableError as e:
    stderr.writeLine "runCommand failed: " & cmd & " (" & $e.name & "): " & e.msg
    false

proc spawnInTerminal*(args: seq[string]; workingDir = ""): bool =
  ## Run `args` directly (no shell, no hold prompt) inside the user's terminal.
  if args.len == 0:
    return false
  if workingDir.len > 0 and not dirExists(workingDir):
    stderr.writeLine "spawnInTerminal failed: working directory not found: " & workingDir
    return false

  let parts = tokenize(chooseTerminal())
  if parts.len == 0:
    stderr.writeLine "spawnInTerminal failed: No terminal emulator configured or found."
    return false

  let exe = parts[0]
  let exePath = findExe(exe)
  if exePath.len == 0:
    stderr.writeLine "spawnInTerminal failed: Terminal emulator '" & exe & "' not found."
    return false

  let termArgs = if parts.len > 1: parts[1..^1] else: @[]
  let argv = terminalCommandArgs(exe.extractFilename(), termArgs, args,
                                 wezSeparator = true)
  try:
    discard startProcess(exePath, args = argv, workingDir = workingDir,
                         options = {poDaemon, poParentStreams})
    true
  except CatchableError as e:
    stderr.writeLine "spawnInTerminal failed: " & args[0] & " (" & $e.name & "): " & e.msg
    false

proc spawnShellCommand*(cmd: string): bool =
  ## Execute *cmd* via /bin/sh in the background; return success.
  try:
    discard startProcess("/bin/sh", args = ["-c", cmd],
                         options = {poDaemon, poParentStreams})
    true
  except CatchableError as e:
    stderr.writeLine "spawnShellCommand failed: " & cmd & " (" & $e.name & "): " & e.msg
    false

proc spawnProcess*(exe: string; args: openArray[string]; workingDir = ""): bool =
  ## Execute *exe* directly without a shell in the background; return success.
  if workingDir.len > 0 and not dirExists(workingDir):
    stderr.writeLine "spawnProcess failed: working directory not found: " & workingDir
    return false
  try:
    discard startProcess(exe, args = args,
                         workingDir = workingDir,
                         options = {poDaemon, poParentStreams, poUsePath})
    true
  except CatchableError as e:
    stderr.writeLine "spawnProcess failed: " & exe & " (" & $e.name & "): " & e.msg
    false

proc openUrl*(url: string): bool =
  ## Open *url* with xdg-open or gio (no shell involved).
  result = openWithSystem(url)
  if not result:
    stderr.writeLine "openUrl failed: no working xdg-open or gio for " & url
