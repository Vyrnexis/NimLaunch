## font_fallback.nim — extra fonts for what the configured one lacks (CJK,
## emoji, ...). Nothing is looked up until such a character has to be drawn.
##
## Outline fonts are attached to the primary fonts as SDL_ttf fallbacks.
## Bitmap fonts (colour emoji) only come in one large size, so they are kept
## apart: their parts of a string are rendered alone and scaled down.

import std/[osproc, streams, strutils, sets, unicode]
import sdl3
import sdl3_ttf

const
  MaxFallbackFiles = 8 ## bounds memory and fc-match runs
  ZeroWidthJoiner = 0x200D'i32

type
  FallbackFile = object
    path: string
    face: int ## face within a .ttc collection

  Fallbacks* = object
    files*: seq[FallbackFile] ## in the order found; kept across size changes
    outline: seq[Font]       ## open fonts attached to the primary ones
    bitmap: seq[Font]        ## open bitmap fonts, rendered on their own
    checked: HashSet[int32]  ## codepoints already dealt with, found or not
    colored: HashSet[int32]  ## those a bitmap font draws

proc ignorable(cp: int32): bool =
  ## Control and format characters and variation selectors have no glyph of
  ## their own to look for.
  cp < 0x20 or cp in 0x7F'i32 .. 0x9F'i32 or cp in 0x200B'i32 .. 0x200F'i32 or
    cp in 0x2028'i32 .. 0x202E'i32 or cp in 0x2060'i32 .. 0x2064'i32 or
    cp in 0xFE00'i32 .. 0xFE0F'i32 or cp in 0xE0000'i32 .. 0xE01EF'i32

proc isAscii(text: string): bool =
  for c in text:
    if c >= '\x80':
      return false
  true

proc fcMatch(pattern: string): FallbackFile =
  ## The font fontconfig picks for `pattern`; an empty path when it cannot run.
  try:
    let p = startProcess("fc-match",
        args = @["-f", "%{file}\n%{index}\n", pattern],
        options = {poUsePath, poStdErrToStdOut})
    defer: close(p)
    ## Any fontconfig warnings come first; the answer is the last two lines.
    let lines = p.outputStream.readAll().strip().splitLines()
    if lines.len >= 2:
      result = FallbackFile(path: lines[^2], face: parseInt(lines[^1]))
  except CatchableError as e:
    stderr.writeLine "NimLaunch warning: fc-match failed: " & e.msg

proc openFace(file: FallbackFile; size: int): Font =
  let props = createProperties()
  defer: destroyProperties(props)
  discard setStringProperty(props, PROP_FONT_CREATE_FILENAME_STRING,
      file.path.cstring)
  discard setFloatProperty(props, PROP_FONT_CREATE_SIZE_FLOAT, size.cfloat)
  discard setNumberProperty(props, PROP_FONT_CREATE_FACE_NUMBER, file.face.int64)
  openFontWithProperties(props)

proc attach(fb: var Fallbacks; main: Font; file: FallbackFile;
    fonts: openArray[tuple[font: Font, size: int]]) =
  ## Keep `main` (opened from `file` at the first size) for `fonts`. A
  ## fallback must have the size of the font it serves, so each size of an
  ## outline font is opened separately; fonts of equal size share one.
  if not fontIsScalable(main):
    fb.bitmap.add main
    return
  fb.outline.add main
  var current = main
  var size = fonts[0].size
  for (font, wanted) in fonts:
    if wanted != size:
      current = openFace(file, wanted)
      size = wanted
      if current.isNil:
        continue
      fb.outline.add current
    discard addFallbackFont(font, current)

proc find(cp: int32): tuple[file: FallbackFile, wantsEmoji: bool] =
  let hex = toHex(cp, 6).toLowerAscii
  ## Pictographs: ask for the colour emoji font before any text font.
  result.wantsEmoji = cp >= 0x1F000 or cp in 0x2300'i32 .. 0x2BFF'i32
  result.file = fcMatch((if result.wantsEmoji: "emoji" else: "") &
      ":charset=" & hex)

proc cover*(fb: var Fallbacks; text: string;
    fonts: openArray[tuple[font: Font, size: int]]): bool =
  ## Load fonts for the characters of `text` that `fonts` (the first one being
  ## the primary) lack. True when one was added: anything measured or rendered
  ## before may now be stale.
  if isAscii(text):
    return false
  for rune in text.runes:
    let cp = int32(rune)
    if cp < 0x80 or fb.checked.containsOrIncl(cp) or ignorable(cp):
      continue
    ## Also true when an outline fallback already has it.
    if fontHasGlyph(fonts[0].font, cp.uint32):
      continue
    var known = false
    for font in fb.bitmap:
      known = known or fontHasGlyph(font, cp.uint32)
    if known:
      fb.colored.incl cp
    if known or fb.files.len >= MaxFallbackFiles:
      continue
    var (file, wantsEmoji) = find(cp)
    var font: Font = nil
    while file.path.len > 0:
      font = openFace(file, fonts[0].size)
      ## fc-match always answers, whether or not a font has the character.
      if not font.isNil and fontHasGlyph(font, cp.uint32):
        break
      if not font.isNil:
        closeFont(font)
        font = nil
      if not wantsEmoji:
        break
      wantsEmoji = false
      file = fcMatch(":charset=" & toHex(cp, 6).toLowerAscii)
    if not font.isNil:
      fb.files.add file
      if not fontIsScalable(font):
        fb.colored.incl cp
      fb.attach(font, file, fonts)
      result = true

proc close*(fb: var Fallbacks) =
  ## Close the fallback fonts, keeping what was learnt. Close the primary
  ## fonts first: closing those detaches their fallbacks.
  for font in fb.outline:
    closeFont(font)
  for font in fb.bitmap:
    closeFont(font)
  fb.outline.setLen(0)
  fb.bitmap.setLen(0)

proc reopen*(fb: var Fallbacks;
    fonts: openArray[tuple[font: Font, size: int]]) =
  ## Attach the known fallback files to newly loaded primary fonts.
  for file in fb.files:
    let font = openFace(file, fonts[0].size)
    if not font.isNil:
      fb.attach(font, file, fonts)

proc bitmapFor(fb: Fallbacks; cp: int32): Font =
  ## The bitmap font that has to draw `cp`, or nil for the primary font. An
  ## outline fallback loaded later does not take over, so text stays put.
  if cp in fb.colored:
    for font in fb.bitmap:
      if fontHasGlyph(font, cp.uint32):
        return font

iterator parts(fb: Fallbacks; primary: Font;
    text: string): tuple[font: Font, a, b: int] =
  ## Byte ranges of `text` with the font that draws each. Joiners, selectors
  ## and what follows a joiner stay with their emoji so it can be shaped.
  var
    font = primary
    start = 0
    i = 0
    joined = false
  while i < text.len:
    var rune: Rune
    let at = i
    fastRuneAt(text, i, rune, true)
    let cp = int32(rune)
    var next = fb.bitmapFor(cp)
    if next.isNil:
      next =
        if font != primary and (ignorable(cp) or
            (joined and fontHasGlyph(font, cp.uint32))): font
        else: primary
    joined = cp == ZeroWidthJoiner
    if next != font:
      if at > start:
        yield (font, start, at)
      font = next
      start = at
  if text.len > start:
    yield (font, start, text.len)

proc isPlain(fb: Fallbacks; text: string): bool =
  fb.bitmap.len == 0 or isAscii(text)

proc rawSize(font: Font; text: string; a, b: int): (int, int) =
  var w, h: cint
  discard getStringSize(font, cast[cstring](unsafeAddr text[a]), csize_t(b - a),
      w, h)
  (w.int, h.int)

proc scaledWidth(width, height, toHeight: int): int =
  max(1, (width * toHeight + height div 2) div max(1, height))

proc textSize*(fb: Fallbacks; primary: Font; text: string): (int, int) =
  ## Size of `text` as `renderSurface` draws it.
  if text.len == 0 or fb.isPlain(text):
    var w, h: cint
    discard getStringSize(primary, text.cstring, text.len.csize_t, w, h)
    return (w.int, h.int)
  let height = getFontHeight(primary).int
  result[1] = height
  for (font, a, b) in fb.parts(primary, text):
    let (w, h) = rawSize(font, text, a, b)
    if font == primary:
      result[0] += w
      result[1] = max(result[1], h)
    else:
      result[0] += scaledWidth(w, h, height)

proc scaleTo(surface: ptr Surface; width, height: int): ptr Surface =
  ## Scale to exactly the given size, consuming `surface`. Halving first keeps
  ## a large reduction from skipping pixels.
  result = surface
  while not result.isNil and (result.h != height or result.w != width):
    let half = result.h >= 2 * height
    let next = scaleSurface(result,
        cint(if half: max(1, result.w.int div 2) else: width),
        cint(if half: result.h.int div 2 else: height), SCALEMODE_LINEAR)
    destroySurface(result)
    result = next

proc renderSurface*(fb: Fallbacks; primary: Font; text: string;
    color: Color): ptr Surface =
  ## Like `renderTextBlended`, with bitmap glyphs scaled to the font height.
  if fb.isPlain(text):
    return renderTextBlended(primary, text.cstring, text.len.csize_t, color)
  let height = getFontHeight(primary).int
  let (width, fullHeight) = fb.textSize(primary, text)
  result = createSurface(width.cint, fullHeight.cint, PIXELFORMAT_ARGB8888)
  if result.isNil:
    return
  var x = 0
  for (font, a, b) in fb.parts(primary, text):
    var part = renderTextBlended(font, cast[cstring](unsafeAddr text[a]),
        csize_t(b - a), color)
    if part.isNil:
      continue
    if font != primary:
      part = scaleTo(part, scaledWidth(part.w.int, part.h.int, height), height)
      if part.isNil:
        continue
    ## Copy the alpha channel as is instead of blending onto transparency.
    discard setSurfaceBlendMode(part, BLENDMODE_NONE)
    var dst = Rect(x: x.cint, y: 0, w: part.w, h: part.h)
    discard blitSurface(part, nil, result, dst.addr)
    x += part.w
    destroySurface(part)
