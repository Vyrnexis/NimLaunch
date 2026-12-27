import std/os

let root = thisDir()

# Vendored packages
switch("path", root / "packages" / "sdl3")
switch("path", root / "packages" / "parsetoml")

# Core runtime model (required for SDL3 image threads and ARC destructors)
switch("mm", "orc")
switch("threads", "on")

# Nimble's own `build` and `install` define this but pass no flags, which would
# make a debug binary.
let plainNimble = defined(NimblePkgVersion) and not defined(release) and
  not defined(debug)
if plainNimble:
  switch("d", "release")
  switch("opt", "speed")
  switch("stackTrace", "off") # Nim's own config has already been read
  switch("lineTrace", "off")
  switch("passC", "-march=native -mtune=native")

# Release optimizations
if defined(release) or plainNimble:
  switch("d", "lto")
  switch("passC", "-ffunction-sections -fdata-sections")
  switch("passL", "-Wl,--gc-sections -s")
