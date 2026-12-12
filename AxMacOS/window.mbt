///|
/// Which apps have a window under a point. Accessibility can hit-test one app
/// at a time, so this decides whom to ask, and in what order.

///|
/// Most apps tried under one point. Several overlays can be stacked.
let owners_max : Int32 = 8

///|
/// An app with a window under the point, and that window's layer: 0 for
/// normal windows, higher for panels, menus and overlays.
#derive(Eq, Debug)
pub struct WindowOwner {
  pid : Int32
  layer : Int32
}

///|
priv struct Window {
  pid : Int32
  layer : Int32
  owner : String
  alpha : Double
  frame : @core.Rect
}

///|
/// Layers the window server uses for the pointer and the menu bar.
priv struct Levels {
  cursor : Int32
  menu_bar : Int32
}

///|
/// The apps of `windows` (front to back) under `(x, y)`, each once, at its
/// frontmost window there.
///
/// Passed over: `skip_pids`, invisible windows, and anything at the pointer's
/// layer or above (macOS draws the pointer as a window there while the screen
/// is recorded, and recorders put click halos there). The window server's own
/// windows are passed over too, except the menu bar, which hides all below it.
fn owners_under(
  windows : Array[Window],
  x : Double,
  y : Double,
  skip_pids~ : Array[Int32],
  levels~ : Levels,
) -> Array[WindowOwner] {
  let owners : Array[WindowOwner] = []
  for w in windows {
    if owners.length() >= owners_max {
      break
    }
    if !w.frame.contains(x, y) ||
      skip_pids.contains(w.pid) ||
      w.alpha <= 0.0 ||
      w.layer >= levels.cursor {
      continue
    }
    if w.owner == "Window Server" {
      if w.layer == levels.menu_bar {
        break
      }
      continue
    }
    if !owners.iter().any(o => o.pid == w.pid) {
      owners.push({ pid: w.pid, layer: w.layer, })
    }
  }
  owners
}

///|
fn window_of(info : @CoreFoundation.CFDictionary) -> Window? {
  let get = (key : @CoreFoundation.CFString?) => {
    key.bind(key => @CoreFoundation.cf_dictionary_get(info, key))
  }
  guard get(@CoreGraphics.k_cg_window_owner_pid()).bind(int_of) is Some(pid) &&
    get(@CoreGraphics.k_cg_window_bounds()) is Some(bounds) else {
    return None
  }
  let (ok, rect) = @CoreGraphics.cg_rect_make_with_dictionary_representation(
    @CoreFoundation.CFDictionary::try_from_cftype(bounds),
  )
  guard ok else { return None }
  Some({
    pid: pid.to_int(),
    layer: get(@CoreGraphics.k_cg_window_layer())
    .bind(int_of)
    .unwrap_or(0L)
    .to_int(),
    owner: get(@CoreGraphics.k_cg_window_owner_name()).map_or("", text_of),
    alpha: get(@CoreGraphics.k_cg_window_alpha())
    .bind(@CoreFoundation.CFNumber::try_from_cftype)
    .map_or(1.0, @CoreFoundation.cf_number_get_f64),
    frame: {
      x: rect.origin.x,
      y: rect.origin.y,
      w: rect.size.width,
      h: rect.size.height,
    },
  })
}

///|
extern "C" fn copy_windows_ffi() -> @CoreFoundation.CFArray = "mbt_ax_copy_windows"

///|
/// Front-to-back apps with a window under `(x, y)` (points, top-left origin),
/// at most 8. This process and `skip_pids` are left out, as are the pointer
/// and other window server decorations. Empty over the menu bar. Needs no
/// permission.
pub fn window_owners_at(
  x : Double,
  y : Double,
  skip_pids~ : Array[Int32] = [],
) -> Array[WindowOwner] {
  let level = (key : @CoreGraphics.CGWindowLevelKey, usual : Int32) => {
    @CoreGraphics.cg_window_level_for_key(key) catch {
      _ => usual
    }
  }
  guard @Objc2Runtime.CFRetained::adopt(copy_windows_ffi()) is Some(list) else {
    return []
  }
  let windows = list.with_raw(list => {
    let windows : Array[Window] = []
    for i in 0L..<@CoreFoundation.cf_array_count(list) {
      if @CoreFoundation.cf_array_get_value(list, i)
        .bind(@CoreFoundation.CFDictionary::try_from_cftype)
        .bind(window_of)
        is Some(w) {
        windows.push(w)
      }
    }
    windows
  })
  owners_under(windows, x, y, skip_pids=[own_pid(), ..skip_pids], levels={
    cursor: level(
      @CoreGraphics.CGWindowLevelKey::cursor_window_level_key(),
      2147483630,
    ),
    menu_bar: level(
      @CoreGraphics.CGWindowLevelKey::main_menu_window_level_key(),
      24,
    ),
  })
}
