## utils.nim — shared helper routines

import std/[os, strutils, options, syncio, tempfiles]
import ./state

proc normalizePrefix*(prefix: string): string =
  ## Canonicalise user-configured prefixes by trimming colons/whitespace and
  ## lowercasing so parsing is resilient to variants like ":g", "g:" or ":G:".
  prefix.strip(chars = Whitespace + {':'}).toLowerAscii

# ── Colour helpers ──────────────────────────────────────────────────────
proc parseHexRgb8*(hex: string): Option[Rgb] =
  ## Parse "#RRGGBB" into Rgb; return none on bad input.
  if hex.len != 7 or hex[0] != '#':
    return none(Rgb)
  try:
    let r = parseHexInt(hex[1..2])
    let g = parseHexInt(hex[3..4])
    let b = parseHexInt(hex[5..6])
    some(Rgb(r: uint8(r), g: uint8(g), b: uint8(b)))
  except ValueError:
    none(Rgb)

# ── Files ───────────────────────────────────────────────────────────────
proc writeFileAtomic*(path, content: string) =
  ## Replace `path` in one step, so that a crash or a full disk never leaves it
  ## half written. The temporary file shares its directory to make the move a
  ## rename, and is always newly created: a leftover or a link is never followed.
  createDir(path.parentDir)
  let (file, tmp) = createTempFile(path.extractFilename & ".", ".tmp",
      path.parentDir)
  try:
    try:
      file.write(content)
    finally:
      file.close()
    ## Nim ignores errors of the final flush, such as a full disk.
    if getFileSize(tmp) != content.len:
      raise newException(IOError, "incomplete write to " & tmp)
    moveFile(tmp, path)
  except IOError, OSError:
    discard tryRemoveFile(tmp)
    raise
