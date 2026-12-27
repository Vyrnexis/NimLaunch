## single_instance.nim — advisory lock that keeps one launcher open, and the
## hotkey toggle that asks the running one to quit.

import std/[os, strutils, exitprocs, posix]
import ./paths

when not declared(flock):
  proc flock(fd: cint; operation: cint): cint {.importc,
      header: "<sys/file.h>".}

var
  lockFilePath = ""
  lockFd: cint = -1

const
  LOCK_EX = 2.cint
  LOCK_NB = 4.cint
  LOCK_UN = 8.cint

proc releaseSingleInstanceLock() =
  ## Release advisory file lock and cleanup lock file descriptor.
  if lockFd >= 0:
    discard flock(lockFd, LOCK_UN)
    discard close(lockFd)
    lockFd = -1

proc ensureSingleInstance*(): bool =
  ## Obtain an exclusive advisory lock; return false if another instance owns it.
  let cacheDirPath = cacheDir()
  try:
    createDir(cacheDirPath)
  except CatchableError:
    discard
  lockFilePath = cacheDirPath / "nimlaunch.lock"

  var openFlags = O_RDWR or O_CREAT
  when declared(O_CLOEXEC):
    openFlags = openFlags or O_CLOEXEC
  let fd = open(lockFilePath.cstring, openFlags, 0o600)
  if fd < 0:
    stderr.writeLine "NimLaunch warning: unable to open lock file at " & lockFilePath
    return true

  if flock(fd, LOCK_EX or LOCK_NB) != 0:
    discard close(fd)
    return false

  discard ftruncate(fd, 0)
  discard lseek(fd, 0, 0)
  let pidStr = $getCurrentProcessId() & "\n"
  discard write(fd, pidStr.cstring, pidStr.len.cint)

  lockFd = fd
  addExitProc(releaseSingleInstanceLock)
  true

proc closeRunningInstance*(): bool =
  ## Ask the instance that holds the lock to quit (hotkey toggle behaviour).
  ## SDL turns SIGTERM into EVENT_QUIT, so the other instance shuts down cleanly.
  var pid = 0
  try:
    pid = parseInt(readFile(lockFilePath).strip())
  except CatchableError:
    return false
  if pid <= 0 or pid == getCurrentProcessId():
    return false
  try:
    if readFile("/proc/" & $pid & "/comm").strip() != "nimlaunch":
      return false
  except CatchableError:
    discard # no procfs: trust the lock holder's PID
  kill(Pid(pid), SIGTERM) == 0
