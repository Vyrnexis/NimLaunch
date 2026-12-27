import std/[unittest, options, os]
import ../src/[utils, state, line_edit]

suite "Utils tests":
  test "parseHexRgb8 valid colors":
    let c1 = parseHexRgb8("#000000")
    check isSome(c1)
    check get(c1) == Rgb(r: 0, g: 0, b: 0)

    let c2 = parseHexRgb8("#FFFFFF")
    check isSome(c2)
    check get(c2) == Rgb(r: 255, g: 255, b: 255)

    let c3 = parseHexRgb8("#1E1E2E")
    check isSome(c3)
    check get(c3) == Rgb(r: 0x1E, g: 0x1E, b: 0x2E)

  test "parseHexRgb8 invalid colors":
    check isNone(parseHexRgb8(""))
    check isNone(parseHexRgb8("FFFFFF")) # missing #
    check isNone(parseHexRgb8("#FFFFF"))  # too short
    check isNone(parseHexRgb8("#FFFFFFF")) # too long
    check isNone(parseHexRgb8("#GGGGGG")) # invalid hex characters

  test "normalizePrefix":
    check normalizePrefix(":g") == "g"
    check normalizePrefix("g:") == "g"
    check normalizePrefix(":G:") == "g"
    check normalizePrefix("  :svc:  ") == "svc"
    check normalizePrefix("sys") == "sys"

  test "cursor movement respects UTF-8 boundaries":
    let text = "aé€b"
    check prevRunePos(text, text.len) == text.len - 1
    check prevRunePos(text, 3) == 1
    check prevRunePos(text, 0) == 0
    check nextRunePos(text, 1) == 3
    check nextRunePos(text, 3) == 6
    check nextRunePos(text, text.len) == text.len

  test "insert puts text at the cursor":
    var edit = LineEdit(text: "ac", cursor: 1)
    edit.insert("é")
    check edit == LineEdit(text: "aéc", cursor: 3)
    edit.cursor = 99
    edit.insert("!")
    check edit == LineEdit(text: "aéc!", cursor: 5)

  test "deleteBefore and deleteAfter remove whole runes":
    var edit = LineEdit(text: "aéb", cursor: 3)
    check edit.deleteBefore()
    check edit == LineEdit(text: "ab", cursor: 1)
    edit.cursor = 0
    check not edit.deleteBefore()
    check edit.text == "ab"
    edit = LineEdit(text: "é€")
    check edit.deleteAfter()
    check edit.text == "€"
    edit.cursor = edit.text.len
    check not edit.deleteAfter()
    check edit.text == "€"

  test "deleteWordBefore skips trailing spaces then one word":
    var edit = LineEdit(text: "foo bar  baz", cursor: 12)
    check edit.deleteWordBefore()
    check edit == LineEdit(text: "foo bar  ", cursor: 9)
    check edit.deleteWordBefore()
    check edit == LineEdit(text: "foo ", cursor: 4)
    var mid = LineEdit(text: "one two", cursor: 4)
    check mid.deleteWordBefore()
    check mid == LineEdit(text: "two", cursor: 0)

suite "writeFileAtomic":
  test "a leftover link is not followed and nothing is left behind":
    let dir = getTempDir() / "nimlaunch-atomic-" & $getCurrentProcessId()
    createDir(dir)
    defer: removeDir(dir)
    let path = dir / "usage.json"
    let precious = dir / "precious"
    writeFile(precious, "keep")
    createSymlink(precious, path & "." & $getCurrentProcessId() & ".tmp")
    writeFileAtomic(path, "one")
    writeFileAtomic(path, "two")
    check readFile(path) == "two"
    check readFile(precious) == "keep"
    var entries = 0
    for _ in walkDir(dir): inc entries
    check entries == 3
