## line_edit.nim — single-line text editing, shared by the search box and the
## Vim command bar. The cursor is a byte offset, always on a UTF-8 boundary.

from std/strutils import delete

type LineEdit* = object
  text*: string
  cursor*: int

const MaskChar* = "•"

proc prevRunePos*(text: string; pos: int): int =
  ## Byte offset of the rune before `pos` (0 at the start).
  result = min(pos, text.len) - 1
  while result > 0 and (ord(text[result]) and 0xC0) == 0x80:
    dec result
  result = max(result, 0)

proc nextRunePos*(text: string; pos: int): int =
  ## Byte offset just after the rune at `pos` (text.len at the end).
  result = max(pos, 0) + 1
  while result < text.len and (ord(text[result]) and 0xC0) == 0x80:
    inc result
  result = min(result, text.len)

# The delete procs report whether the text changed.

proc insert*(edit: var LineEdit; txt: string) =
  ## Insert `txt` at the cursor and move past it.
  let at = clamp(edit.cursor, 0, edit.text.len)
  edit.text.insert(txt, at)
  edit.cursor = at + txt.len

proc deleteRange(edit: var LineEdit; start, stop: int): bool =
  ## Delete the bytes in start ..< stop and leave the cursor at `start`.
  edit.cursor = start
  if start >= stop:
    return false
  edit.text.delete(start ..< stop)
  true

proc deleteBefore*(edit: var LineEdit): bool =
  ## Delete the rune before the cursor.
  let at = clamp(edit.cursor, 0, edit.text.len)
  edit.deleteRange(prevRunePos(edit.text, at), at)

proc deleteAfter*(edit: var LineEdit): bool =
  ## Delete the rune at the cursor.
  let at = clamp(edit.cursor, 0, edit.text.len)
  edit.deleteRange(at, nextRunePos(edit.text, at))

proc deleteWordBefore*(edit: var LineEdit): bool =
  ## Delete the whitespace-delimited word before the cursor.
  let at = clamp(edit.cursor, 0, edit.text.len)
  var start = at
  while start > 0 and edit.text[start - 1] == ' ':
    dec start
  while start > 0 and edit.text[start - 1] != ' ':
    dec start
  edit.deleteRange(start, at)

proc deleteToStart*(edit: var LineEdit): bool =
  edit.deleteRange(0, clamp(edit.cursor, 0, edit.text.len))

proc moveRune*(edit: var LineEdit; step: int) =
  ## Move the cursor one rune left (-1) or right (1).
  edit.cursor =
    if step < 0: prevRunePos(edit.text, edit.cursor)
    else: nextRunePos(edit.text, edit.cursor)

proc masked*(edit: LineEdit): LineEdit =
  ## One bullet per character of a password, with the cursor at the same one.
  for i in 0 ..< edit.text.len:
    if (ord(edit.text[i]) and 0xC0) != 0x80:
      if i < edit.cursor:
        result.cursor += MaskChar.len
      result.text.add MaskChar
