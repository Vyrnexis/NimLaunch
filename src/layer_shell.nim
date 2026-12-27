## layer_shell.nim — minimal client for wlr-layer-shell, the Wayland protocol
## that lets a launcher choose its own position and sit above other windows.
##
## SDL owns the display connection, the surface and its input; this module only
## gives a role-less SDL surface the layer role. libwayland-client is loaded at
## runtime so that X11-only systems do not need it. Everything here must run on
## the thread that pumps SDL events, which also dispatches our listeners.

import std/[dynlib, monotimes, os, times]

type
  WlMessage = object
    name, signature: cstring
    types: ptr pointer ## one interface (or nil) per argument

  WlInterface = object
    name: cstring
    version, methodCount: cint
    methods: ptr WlMessage
    eventCount: cint
    events: ptr WlMessage

  RegistryListener = object
    global: proc (data, registry: pointer; name: uint32; iface: cstring;
        version: uint32) {.cdecl.}
    globalRemove: proc (data, registry: pointer; name: uint32) {.cdecl.}

  LayerSurfaceListener = object
    configure: proc (data, surface: pointer; serial, w, h: uint32) {.cdecl.}
    closed: proc (data, surface: pointer) {.cdecl.}

  Anchor* = enum
    ## Bit positions of the protocol's anchor bitfield.
    anTop, anBottom, anLeft, anRight

  Placement* = object
    ## Without anchors the surface is centred; margins only count on the
    ## anchored edges. Sizes and margins are logical pixels.
    width*, height*: int
    anchors*: set[Anchor]
    marginTop*, marginLeft*: int

const
  # Request opcodes: the order of the requests in the protocol XML.
  DisplayGetRegistry = 1'u32
  RegistryBind = 0'u32
  SurfaceCommit = 6'u32
  ShellGetLayerSurface = 0'u32
  ShellDestroy = 1'u32
  LayerSetSize = 0'u32
  LayerSetAnchor = 1'u32
  LayerSetExclusiveZone = 2'u32
  LayerSetMargin = 3'u32
  LayerSetKeyboard = 4'u32
  LayerAckConfigure = 6'u32
  LayerDestroy = 7'u32

  MarshalDestroy = 1'u32 ## WL_MARSHAL_FLAG_DESTROY
  MaxShellVersion = 3'u32 ## newest version whose requests are used here
  LayerTop = 2'u32
  KeyboardExclusive = 1'u32
  ConfigureTimeoutMs = 500 ## then an ordinary window is used instead
  IgnoreOtherZones = -1'i32 ## measure from the screen edge, not from panels

var
  marshal: proc (proxy: pointer; opcode: uint32; iface: pointer;
      version, flags: uint32): pointer {.cdecl, varargs.}
  addListener: proc (proxy, implementation, data: pointer): cint {.cdecl.}
  proxyVersion: proc (proxy: pointer): uint32 {.cdecl.}
  proxyDestroy: proc (proxy: pointer) {.cdecl.}
  roundtrip: proc (display: pointer): cint {.cdecl.}
  registryInterface, surfaceInterface, outputInterface: pointer

  ## The interface tables are read by libwayland for as long as the proxies
  ## live, so they are globals.
  noTypes: array[4, pointer]
  layerSurfaceTypes: array[5, pointer]
  shellMethods: array[2, WlMessage]
  layerMethods: array[8, WlMessage]
  layerEvents: array[2, WlMessage]
  shellInterface, layerInterface: WlInterface

  shell, layerSurface, wlSurface, wlDisplay: pointer
  configured, wasClosed: bool

proc loadClient(): bool =
  ## Resolve the libwayland-client entry points once.
  if marshal != nil:
    return true
  let lib = loadLib("libwayland-client.so.0")
  if lib.isNil:
    return false
  let marshalSym = lib.symAddr("wl_proxy_marshal_flags") # libwayland 1.20+
  addListener = cast[typeof(addListener)](lib.symAddr("wl_proxy_add_listener"))
  proxyVersion = cast[typeof(proxyVersion)](lib.symAddr("wl_proxy_get_version"))
  proxyDestroy = cast[typeof(proxyDestroy)](lib.symAddr("wl_proxy_destroy"))
  roundtrip = cast[typeof(roundtrip)](lib.symAddr("wl_display_roundtrip"))
  registryInterface = lib.symAddr("wl_registry_interface")
  surfaceInterface = lib.symAddr("wl_surface_interface")
  outputInterface = lib.symAddr("wl_output_interface")
  if marshalSym.isNil or addListener.isNil or proxyVersion.isNil or
      proxyDestroy.isNil or roundtrip.isNil or registryInterface.isNil or
      surfaceInterface.isNil or outputInterface.isNil:
    return false
  marshal = cast[typeof(marshal)](marshalSym)
  true

proc buildInterfaces() =
  ## The tables wayland-scanner would generate. Signature letters: n new_id,
  ## o object (? = nullable), u uint, i int, s string; a leading digit is the
  ## version that introduced the message.
  template msg(n, sig: string): WlMessage =
    WlMessage(name: n, signature: sig, types: addr noTypes[0])
  layerMethods = [msg("set_size", "uu"), msg("set_anchor", "u"),
      msg("set_exclusive_zone", "i"), msg("set_margin", "iiii"),
      msg("set_keyboard_interactivity", "u"), msg("get_popup", "o"),
      msg("ack_configure", "u"), msg("destroy", "")]
  layerEvents = [msg("configure", "uuu"), msg("closed", "")]
  layerInterface = WlInterface(name: "zwlr_layer_surface_v1",
      version: cint(MaxShellVersion), methodCount: cint(layerMethods.len),
      methods: addr layerMethods[0], eventCount: cint(layerEvents.len),
      events: addr layerEvents[0])
  layerSurfaceTypes = [pointer(addr layerInterface), surfaceInterface,
      outputInterface, nil, nil]
  shellMethods = [WlMessage(name: "get_layer_surface", signature: "no?ous",
      types: addr layerSurfaceTypes[0]), msg("destroy", "3")]
  shellInterface = WlInterface(name: "zwlr_layer_shell_v1",
      version: cint(MaxShellVersion), methodCount: cint(shellMethods.len),
      methods: addr shellMethods[0])

proc onGlobal(data, registry: pointer; name: uint32; iface: cstring;
    version: uint32) {.cdecl.} =
  if shell.isNil and iface == cstring"zwlr_layer_shell_v1":
    let wanted = min(version, MaxShellVersion)
    shell = marshal(registry, RegistryBind, addr shellInterface, wanted, 0'u32,
        name, shellInterface.name, wanted, pointer(nil))

proc onGlobalRemove(data, registry: pointer; name: uint32) {.cdecl.} =
  discard

proc onConfigure(data, surface: pointer; serial, w, h: uint32) {.cdecl.} =
  ## `w` and `h` repeat the size we asked for, so only the reply matters.
  discard marshal(surface, LayerAckConfigure, nil, proxyVersion(surface),
      0'u32, serial)
  configured = true

proc onClosed(data, surface: pointer) {.cdecl.} =
  wasClosed = true

var
  registryListener = RegistryListener(global: onGlobal,
      globalRemove: onGlobalRemove)
  layerListener = LayerSurfaceListener(configure: onConfigure, closed: onClosed)

proc connect*(display: pointer): bool =
  ## Bind the layer shell on SDL's `wl_display`; false when libwayland or the
  ## compositor (GNOME, for one) does not have it.
  if display.isNil or not loadClient():
    return false
  buildInterfaces()
  wlDisplay = display
  let registry = marshal(display, DisplayGetRegistry, registryInterface,
      proxyVersion(display), 0'u32, pointer(nil))
  if registry.isNil:
    return false
  discard addListener(registry, addr registryListener, nil)
  discard roundtrip(display)
  proxyDestroy(registry)
  not shell.isNil

proc active*(): bool =
  ## True while the window is a layer surface.
  not layerSurface.isNil

proc closed*(): bool =
  ## True once the compositor dismissed the surface, e.g. with its monitor.
  wasClosed

proc place*(p: Placement) =
  ## Set size and position. It takes effect with the next frame.
  if layerSurface.isNil:
    return
  let version = proxyVersion(layerSurface)
  var anchorBits = 0'u32
  for anchor in p.anchors:
    anchorBits = anchorBits or (1'u32 shl ord(anchor))
  discard marshal(layerSurface, LayerSetSize, nil, version, 0'u32,
      uint32(max(1, p.width)), uint32(max(1, p.height)))
  discard marshal(layerSurface, LayerSetAnchor, nil, version, 0'u32, anchorBits)
  discard marshal(layerSurface, LayerSetMargin, nil, version, 0'u32,
      int32(p.marginTop), 0'i32, 0'i32, int32(p.marginLeft))

proc attach*(surface, output: pointer; namespace: string; p: Placement): bool =
  ## Turn SDL's role-less `surface` into a layer surface. A nil `output` lets
  ## the compositor choose, normally the monitor in use. Must run before the
  ## first frame is drawn. Returns once the compositor has accepted it.
  if shell.isNil or surface.isNil:
    return false
  layerSurface = marshal(shell, ShellGetLayerSurface, addr layerInterface,
      proxyVersion(shell), 0'u32, pointer(nil), surface, output, LayerTop,
      namespace.cstring)
  if layerSurface.isNil:
    return false
  wlSurface = surface
  discard addListener(layerSurface, addr layerListener, nil)
  let version = proxyVersion(layerSurface)
  discard marshal(layerSurface, LayerSetExclusiveZone, nil, version, 0'u32,
      IgnoreOtherZones)
  discard marshal(layerSurface, LayerSetKeyboard, nil, version, 0'u32,
      KeyboardExclusive)
  place(p)
  ## The protocol wants an empty commit, then a configure, then content.
  discard marshal(wlSurface, SurfaceCommit, nil, proxyVersion(wlSurface), 0'u32)
  ## A roundtrip alone does not promise one: the compositor may wait for its
  ## next layout or repaint.
  let deadline = getMonoTime() + initDuration(milliseconds = ConfigureTimeoutMs)
  while roundtrip(wlDisplay) >= 0 and not configured and not wasClosed and
      getMonoTime() < deadline:
    sleep(2)
  configured and not wasClosed

proc detach*() =
  ## Drop the role. Call before SDL destroys the window and its surface.
  if not layerSurface.isNil:
    discard marshal(layerSurface, LayerDestroy, nil,
        proxyVersion(layerSurface), MarshalDestroy)
    layerSurface = nil
  if not shell.isNil:
    if proxyVersion(shell) >= 3:
      discard marshal(shell, ShellDestroy, nil, proxyVersion(shell),
          MarshalDestroy)
    else:
      proxyDestroy(shell)
    shell = nil
  wlSurface = nil
  configured = false
  wasClosed = false
