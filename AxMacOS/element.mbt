///|
/// The element under a point: the app is found by window, hit-tested on its
/// own, and the elements read from the hit up to its window.

///|
/// Overall limit (seconds) for `element_at`.
let element_deadline_s : Double = 0.15

///|
/// IPC timeout (seconds) for the hit-test itself. The first one in an app that
/// has not been asked before can take 20 ms.
let hit_timeout_s : Double = 0.25

///|
/// Elements read in full; those above get only what names the page and window.
let full_depth : Int32 = 8

///|
/// Most elements read from the hit upwards.
let depth_max : Int32 = 30

///|
/// The element under a point.
pub struct ElementHit {
  pid : Int32
  /// The app's name.
  app : String
  /// The hit element first, then its ancestors, ending at the window when it
  /// was reached. At most 30; never empty. Past the first 8, only role, title,
  /// DOM id, classes, URLs and frame are read.
  chain : Array[@core.Node]
  /// Accessibility calls made, and milliseconds taken, over every app tried.
  calls : Int32
  elapsed_ms : Double
}

///|
#borrow(app)
extern "C" fn copy_element_at_ffi(
  app : Element,
  x : Double,
  y : Double,
) -> Element = "mbt_ax_copy_element_at"

///|
#borrow(el, names)
extern "C" fn copy_attributes_ffi(
  el : Element,
  names : @CoreFoundation.CFArray,
) -> @CoreFoundation.CFArray = "mbt_ax_copy_attributes"

///|
/// Attribute names to ask for together, in the order the answer comes.
priv struct Names {
  names : Array[String]
  list : Owned[@CoreFoundation.CFArray]
}

///|
fn Names::new(names : Array[String]) -> Names? {
  let strings = names.filter_map(cf_string)
  guard strings.length() == names.length() &&
    @CoreFoundation.cf_mutable_array() is Some(list) else {
    return None
  }
  list.with_raw(list => {
    for s in strings {
      s.with_raw(s => @CoreFoundation.cf_array_append_value(list, s))
    }
  })
  Some({ names, list: list.cast_unchecked(), })
}

///|
/// Every attribute a `Node` holds but AXValue, which is read on its own and
/// only where it can be the label.
let full_names : Array[String] = [
  "AXRole", "AXSubrole", "AXRoleDescription", "AXDescription", "AXTitle", "AXPlaceholderValue",
  "AXHelp", "AXIdentifier", "AXDOMIdentifier", "AXDOMClassList", "AXURL", "AXDocument",
  "AXFilename", "AXFrame", "AXPosition", "AXSize", "AXParent",
]

///|
let outline_names : Array[String] = [
  "AXRole", "AXTitle", "AXDOMIdentifier", "AXDOMClassList", "AXURL", "AXDocument",
  "AXFrame", "AXPosition", "AXSize", "AXParent",
]

///|
/// The value answering `name` in `values`, which answer `names` in order. It
/// may be a placeholder; the decoders tell.
fn value_named(
  names : Array[String],
  values : @CoreFoundation.CFArray,
  name : String,
) -> @Objc2Runtime.CFType? {
  names
  .search(name)
  .bind(i => @CoreFoundation.cf_array_get_value(values, i.to_int64()))
}

///|
/// The node described by `values`, which answer `names` in order.
fn decode_node(
  names : Array[String],
  values : @CoreFoundation.CFArray,
) -> @core.Node {
  let get = (name : String) => value_named(names, values, name)
  let text = (name : String) => get(name).map_or("", text_of)
  let url = (name : String) => get(name).map_or("", url_of)
  let frame = match get("AXFrame").bind(rect_of) {
    Some(r) => Some(r)
    None => {
      let origin = get("AXPosition").bind(cf => {
        pair_of(cf, @ApplicationServices.AXValueType::cg_point())
      })
      let size = get("AXSize").bind(cf => {
        pair_of(cf, @ApplicationServices.AXValueType::cg_size())
      })
      match (origin, size) {
        (Some((x, y)), Some((w, h))) => Some({ x, y, w, h, })
        _ => None
      }
    }
  }
  {
    role: text("AXRole"),
    subrole: text("AXSubrole"),
    role_description: text("AXRoleDescription"),
    description: text("AXDescription"),
    title: text("AXTitle"),
    value: "",
    placeholder: text("AXPlaceholderValue"),
    help: text("AXHelp"),
    identifier: text("AXIdentifier"),
    dom_id: text("AXDOMIdentifier"),
    classes: get("AXDOMClassList").map_or([], classes_of),
    url: url("AXURL"),
    document: url("AXDocument"),
    filename: text("AXFilename"),
    frame: frame.filter(r => r.has_area()),
  }
}

///|
/// Whether AXValue could be what labels this element.
fn wants_value(node : @core.Node) -> Bool {
  node.description.is_empty() &&
  node.title.is_empty() &&
  node.placeholder.is_empty() &&
  !(node.role is ("" | "AXTextArea" | "AXWebArea"))
}

///|
/// One element and its parent, or `None` when it did not answer.
fn Query::node(
  self : Query,
  el : Element,
  names : Names,
  value~ : Bool,
) -> (@core.Node, Owned[Element]?)? {
  self.calls += 1
  guard @Objc2Runtime.CFRetained::adopt(
      names.list.with_raw(list => copy_attributes_ffi(el, list)),
    )
    is Some(values) else {
    return None
  }
  values.with_raw(values => {
    let node = decode_node(names.names, values)
    let parent = value_named(names.names, values, "AXParent")
      .bind(Element::try_from_cftype)
      .bind(p => @Objc2Runtime.CFRetained::retain(p))
    let node = if value && wants_value(node) && self.left() > 0.0 {
      { ..node, value: self.value_text(el), }
    } else {
      node
    }
    Some((node, parent))
  })
}

///|
/// AXValue as text. A failure here only loses the label, so it does not end
/// the run.
fn Query::value_text(self : Query, el : Element) -> String {
  guard cf_string("AXValue") is Some(name) else { return "" }
  self.calls += 1
  let value = name.with_raw(name => {
    @ApplicationServices.axui_element_copy_attribute_value(el, name) catch {
      _ => None
    }
  })
  value.map_or("", cf => cf.with_raw(text_of))
}

///|
/// The elements of `app` under `(x, y)`, hit first. Those read before the
/// time ran out are kept.
fn Query::chain(
  self : Query,
  app : Element,
  x : Double,
  y : Double,
) -> Array[@core.Node] {
  let chain : Array[@core.Node] = []
  guard Names::new(full_names) is Some(full) &&
    Names::new(outline_names) is Some(outline) else {
    return chain
  }
  set_timeout(app, self.left().min(hit_timeout_s))
  self.calls += 1
  let mut next = @Objc2Runtime.CFRetained::adopt(copy_element_at_ffi(app, x, y))
  while next is Some(el) && chain.length() < depth_max {
    let left = self.left()
    if left <= 0.0 {
      break
    }
    let is_full = chain.length() < full_depth
    let read = el.with_raw(el => {
      set_timeout(el, left.min(call_timeout_s))
      self.node(el, if is_full { full } else { outline }, value=is_full)
    })
    guard read is Some((node, parent)) else { break }
    chain.push(node)
    next = if node.role is ("AXWindow" | "AXApplication") {
      None
    } else {
      parent
    }
  }
  chain
}

///|
/// Whether the hit found no content in a window above the normal layer: it
/// landed on the window or app itself. Such a window is a transparent overlay
/// (a screen recorder's sheet), and the app below is the one pointed at.
fn is_overlay_miss(layer : Int32, chain : Array[@core.Node]) -> Bool {
  layer != 0 &&
  (chain is [] || chain is [{ role: "AXWindow" | "AXApplication", .. }, ..])
}

///|
/// Whether a Chromium page answered as one blank area: its tree is not built
/// until `AXEnhancedUserInterface` is on.
fn is_unbuilt_page(chain : Array[@core.Node]) -> Bool {
  chain is [{ role: "AXWebArea", .. }, ..]
}

///|
fn app_name(pid : Int32) -> String {
  @AppKit.NSRunningApplication::running_application_with_process_identifier(pid)
  .bind(app => app.localized_name())
  .unwrap_or("")
}

///|
/// The element under `(x, y)` (points, top-left origin of the primary
/// screen), with its ancestors up to the window.
///
/// Asks the apps with a window there from front to back, passing through
/// transparent overlays. This process and `skip_pids` are never asked; `pid`
/// asks that app alone, even behind others. `None` when Accessibility is not
/// granted, nothing is there, or no app answered in time. Read-only: nothing
/// is focused, pressed or moved.
///
/// `deadline_s` covers the whole search and is checked between calls; each
/// call also has its own timeout (0.25 s for a hit-test, 0.05 s for the rest).
/// With an infinite deadline those are the only limits.
///
/// Switches `AXManualAccessibility` on in the apps asked (Electron). With
/// `allow_enhanced_ui`, also switches `AXEnhancedUserInterface` on in a browser
/// whose page has no tree yet; this call then answers with the page as a whole
/// and a later one with the element. See `restore_enhanced_ui`.
pub fn element_at(
  x : Double,
  y : Double,
  deadline_s~ : Double = element_deadline_s,
  allow_enhanced_ui~ : Bool = true,
  pid? : Int32,
  skip_pids~ : Array[Int32] = [],
) -> ElementHit? {
  guard @ApplicationServices.ax_check_process_trusted() else { return None }
  @Objc2Runtime.autoreleasepool(() => {
    let started = @QuartzCore.ca_current_media_time()
    let q = Query::new(deadline_s)
    let owners : Array[WindowOwner] = match pid {
      None => window_owners_at(x, y, skip_pids~)
      Some(pid) =>
        if pid > 0 && pid != own_pid() {
          [{ pid, layer: 0, }]
        } else {
          []
        }
    }
    for owner in owners {
      let { pid, layer, } = owner
      if q.expired() {
        break
      }
      guard app_element(pid) is Some(app) else { continue }
      let chain = app.with_raw(app => {
        set_timeout(app, call_timeout_s)
        let manual = q.enable_manual(app, pid)
        if q.left() <= 0.0 {
          return []
        }
        let chain = q.chain(app, x, y)
        if allow_enhanced_ui && !manual && is_unbuilt_page(chain) {
          set_timeout(app, call_timeout_s)
          ignore(q.enable_enhanced_ui(app, pid))
        }
        chain
      })
      if chain.iter().any(n => n.frame is Some(_)) &&
        !is_overlay_miss(layer, chain) {
        return Some({
          pid,
          app: app_name(pid),
          chain,
          calls: q.calls,
          elapsed_ms: (@QuartzCore.ca_current_media_time() - started) * 1000.0,
        })
      }
    }
    None
  })
}
