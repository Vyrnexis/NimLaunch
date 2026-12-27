## themes.nim — built-in colour themes shipped with NimLaunch.

import ./state

const BuiltinThemes*: seq[Theme] = @[
  Theme(
    name: "Default",
    bgColorHex: "#2E3440",
    fgColorHex: "#D8DEE9",
    highlightBgColorHex: "#88C0D0",
    highlightFgColorHex: "#2E3440",
    borderColorHex: "#8BE9FD",
    matchFgColorHex: "#f8c291"
  ),
  Theme(
    name: "Ayu Dark",
    bgColorHex: "#0F1419",
    fgColorHex: "#BFBDB6",
    highlightBgColorHex: "#59C2FF",
    highlightFgColorHex: "#0F1419",
    borderColorHex: "#1F2328",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Catppuccin Latte",
    bgColorHex: "#EFF1F5",
    fgColorHex: "#4C4F69",
    highlightBgColorHex: "#1E66F5",
    highlightFgColorHex: "#EFF1F5",
    borderColorHex: "#BCC0CC",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Catppuccin Mocha",
    bgColorHex: "#1E1E2E",
    fgColorHex: "#CDD6F4",
    highlightBgColorHex: "#89B4FA",
    highlightFgColorHex: "#1E1E2E",
    borderColorHex: "#313244",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Dracula",
    bgColorHex: "#282A36",
    fgColorHex: "#F8F8F2",
    highlightBgColorHex: "#BD93F9",
    highlightFgColorHex: "#282A36",
    borderColorHex: "#44475A",
    matchFgColorHex: ""
  ),
  Theme(
    name: "GitHub Dark",
    bgColorHex: "#0D1117",
    fgColorHex: "#E6EDF3",
    highlightBgColorHex: "#388BFD",
    highlightFgColorHex: "#0D1117",
    borderColorHex: "#30363D",
    matchFgColorHex: ""
  ),
  Theme(
    name: "GitHub Light",
    bgColorHex: "#FFFFFF",
    fgColorHex: "#1F2328",
    highlightBgColorHex: "#0969DA",
    highlightFgColorHex: "#FFFFFF",
    borderColorHex: "#D1D9E0",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Gruvbox Dark",
    bgColorHex: "#282828",
    fgColorHex: "#EBDBB2",
    highlightBgColorHex: "#83A598",
    highlightFgColorHex: "#282828",
    borderColorHex: "#3C3836",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Gruvbox Light",
    bgColorHex: "#FBF1C7",
    fgColorHex: "#3C3836",
    highlightBgColorHex: "#83A598",
    highlightFgColorHex: "#FBF1C7",
    borderColorHex: "#EBDBB2",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Iceberg",
    bgColorHex: "#323b3d",
    fgColorHex: "#bdd6db",
    highlightBgColorHex: "#3e4c4f",
    highlightFgColorHex: "#323b3d",
    borderColorHex: "#537178",
    matchFgColorHex: "#2d8da1"
  ),
  Theme(
    name: "Monokai Pro",
    bgColorHex: "#2D2A2E",
    fgColorHex: "#FCFCFA",
    highlightBgColorHex: "#78DCE8",
    highlightFgColorHex: "#2D2A2E",
    borderColorHex: "#5B595C",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Nord",
    bgColorHex: "#2E3440",
    fgColorHex: "#D8DEE9",
    highlightBgColorHex: "#88C0D0",
    highlightFgColorHex: "#2E3440",
    borderColorHex: "#4C566A",
    matchFgColorHex: ""
  ),
  Theme(
    name: "One Dark",
    bgColorHex: "#282C34",
    fgColorHex: "#ABB2BF",
    highlightBgColorHex: "#61AFEF",
    highlightFgColorHex: "#282C34",
    borderColorHex: "#3E4451",
    matchFgColorHex: ""
  ),
  Theme(
    name: "One Light",
    bgColorHex: "#FAFAFA",
    fgColorHex: "#383A42",
    highlightBgColorHex: "#4078F2",
    highlightFgColorHex: "#FAFAFA",
    borderColorHex: "#E5E5E6",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Palenight",
    bgColorHex: "#292D3E",
    fgColorHex: "#EEFFFF",
    highlightBgColorHex: "#82AAFF",
    highlightFgColorHex: "#292D3E",
    borderColorHex: "#444267",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Solarized Dark",
    bgColorHex: "#002B36",
    fgColorHex: "#839496",
    highlightBgColorHex: "#268BD2",
    highlightFgColorHex: "#002B36",
    borderColorHex: "#073642",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Solarized Light",
    bgColorHex: "#FDF6E3",
    fgColorHex: "#657B83",
    highlightBgColorHex: "#268BD2",
    highlightFgColorHex: "#FDF6E3",
    borderColorHex: "#EEE8D5",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Synthwave 84",
    bgColorHex: "#2A2139",
    fgColorHex: "#FFFFFF",
    highlightBgColorHex: "#F92AAD",
    highlightFgColorHex: "#2A2139",
    borderColorHex: "#495495",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Tokyo Night",
    bgColorHex: "#1A1B26",
    fgColorHex: "#A9B1D6",
    highlightBgColorHex: "#7AA2F7",
    highlightFgColorHex: "#1A1B26",
    borderColorHex: "#32344A",
    matchFgColorHex: ""
  ),
  Theme(
    name: "Tokyo Night Light",
    bgColorHex: "#D5D6DB",
    fgColorHex: "#343B58",
    highlightBgColorHex: "#34548A",
    highlightFgColorHex: "#D5D6DB",
    borderColorHex: "#CBCCD1",
    matchFgColorHex: ""
  )
]
