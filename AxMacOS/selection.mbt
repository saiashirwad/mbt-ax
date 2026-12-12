///|
/// Where the selected text is, read from the app that holds it.

///|
/// Overall limit (seconds) for `selection`, the focused-element lookup
/// included.
let selection_deadline_s : Double = 0.3

///|
/// Overall limit (seconds) for `SelectionTarget::refresh`.
let refresh_deadline_s : Double = 0.15

///|
/// Text bounds the app may answer with: usable, or as good as missing.
fn usable_rect(cf : Owned[@Objc2Runtime.CFType]) -> Answer[@core.Rect] {
  cf.with_raw(raw => {
    match rect_of(raw) {
      Some(r) if r.has_area() => Got(r)
      _ => Missing
    }
  })
}

///|
fn Query::line_at(self : Query, el : Element, index : Int64) -> Answer[Int64] {
  guard @CoreFoundation.cf_number_i64(index) is Some(n) else { return Missing }
  n
  .with_raw(n => self.attribute_for(el, "AXLineForIndex", n))
  .and_then(cf => cf.with_raw(raw => answer(int_of(raw))))
}

///|
fn Query::line_range(
  self : Query,
  el : Element,
  line : Int64,
) -> Answer[(Int64, Int64)] {
  guard @CoreFoundation.cf_number_i64(line) is Some(n) else { return Missing }
  n
  .with_raw(n => self.attribute_for(el, "AXRangeForLine", n))
  .and_then(cf => cf.with_raw(raw => answer(range_of(raw))))
}

///|
fn Query::range_bounds(
  self : Query,
  el : Element,
  start : Int64,
  end : Int64,
) -> Answer[@core.Rect] {
  guard end > start && make_range(start, end - start) is Some(range) else {
    return Missing
  }
  range
  .with_raw(range => self.attribute_for(el, "AXBoundsForRange", range))
  .and_then(usable_rect)
}

///|
/// Bounds of the part of `line` inside the selection `start..<end`.
fn Query::line_bounds(
  self : Query,
  el : Element,
  line : Int64,
  start : Int64,
  end : Int64,
) -> Answer[@core.Rect] {
  self
  .line_range(el, line)
  .and_then(range => {
    let (line_start, line_len) = range
    self.range_bounds(
      el,
      line_start.max(start),
      (line_start + line_len).min(end),
    )
  })
}

///|
/// Geometry of the characters `start..<end` of a native text element.
fn Query::range_geometry(
  self : Query,
  el : Element,
  start : Int64,
  end : Int64,
) -> @core.SelectionGeometry? {
  let whole = () => {
    self
    .range_bounds(el, start, end)
    .found()
    .map(r => @core.SelectionGeometry::exact(r))
  }
  let first = match self.line_at(el, start) {
    Stopped => return None
    Missing => return whole()
    Got(line) => line
  }
  let last = if end - start == 1L {
    first
  } else {
    match self.line_at(el, end - 1L) {
      Stopped => return None
      Missing => return whole()
      Got(line) => line
    }
  }
  if last < first {
    return None
  }
  if last == first {
    return whole()
  }
  let last_rect = match self.line_bounds(el, last, start, end) {
    Stopped => return None
    found => found.found()
  }
  match self.range_bounds(el, start, end) {
    Stopped => None
    Got(bounds) =>
      Some(@core.SelectionGeometry::exact(bounds, last_line?=last_rect))
    Missing =>
      // No box for the whole selection: join its first and last lines.
      match (self.line_bounds(el, first, start, end), last_rect) {
        (Stopped, _) | (Missing, None) => None
        (Got(a), Some(b)) =>
          Some(@core.SelectionGeometry::exact(a.union(b), last_line=b))
        (Got(only), None) | (Missing, Some(only)) =>
          Some(@core.SelectionGeometry::exact(only))
      }
  }
}

///|
/// Frame of the element an answer names.
fn Query::frame_of(
  self : Query,
  cf : Owned[@Objc2Runtime.CFType],
) -> @core.Rect? {
  cf.with_raw(raw => {
    guard Element::try_from_cftype(raw) is Some(el) else { return None }
    set_timeout(el, call_timeout_s)
    self.attribute(el, "AXFrame").and_then(usable_rect).found()
  })
}

///|
/// Geometry of a web view's selection, which is a range of opaque text
/// markers. The flag is true when the app has a selection but gave no bounds
/// for it: a Chromium page whose full tree is not built yet.
fn Query::marker_geometry(
  self : Query,
  el : Element,
) -> (@core.SelectionGeometry?, Bool) {
  guard self.attribute(el, "AXSelectedTextMarkerRange") is Got(markers) else {
    return (None, false)
  }
  markers.with_raw(raw => {
    match
      self
      .attribute_for(el, "AXBoundsForTextMarkerRange", raw)
      .and_then(usable_rect) {
      Stopped => return (None, false)
      Got(bounds) =>
        return (Some(@core.SelectionGeometry::exact(bounds)), false)
      Missing => ()
    }
    // No bounds. An empty selection has none either, so rule that out first.
    guard @ApplicationServices.AXTextMarkerRange::try_from_cftype(raw)
      is Some(range) else {
      return (None, false)
    }
    let start = range.copy_start_marker() catch { _ => None }
    let end = range.copy_end_marker() catch { _ => None }
    guard start is Some(start) && end is Some(end) && start != end else {
      return (None, false)
    }
    match
      self
      .attribute_for(el, "AXLengthForTextMarkerRange", raw)
      .and_then(cf => cf.with_raw(len => answer(int_of(len)))) {
      Stopped => return (None, false)
      Got(len) if len <= 0L => return (None, false)
      _ => ()
    }
    // Guess from the frames of the elements at the two ends.
    let start_el = start.with_raw(m => {
      self.attribute_for(el, "AXUIElementForTextMarker", m)
    })
    let end_el = end.with_raw(m => {
      self.attribute_for(el, "AXUIElementForTextMarker", m)
    })
    let start_rect = start_el.found().bind(cf => self.frame_of(cf))
    let end_rect = match (start_el, end_el) {
      (Got(a), Got(b)) if a == b => start_rect
      _ => end_el.found().bind(cf => self.frame_of(cf))
    }
    if self.stopped {
      (None, true)
    } else {
      (@core.SelectionGeometry::approximate(start_rect, end_rect), true)
    }
  })
}

///|
/// Geometry of the selection in the focused element `el`, with the same flag
/// as `marker_geometry`.
fn Query::geometry(
  self : Query,
  el : Element,
) -> (@core.SelectionGeometry?, Bool) {
  let range = match self.attribute(el, "AXSelectedTextRange") {
    Stopped => return (None, false)
    Missing => None
    Got(cf) => cf.with_raw(range_of)
  }
  if range is Some((start, len)) && len > 0L {
    let found = self.range_geometry(el, start, start + len)
    if found is Some(_) || self.stopped {
      return (found, false)
    }
  }
  self.marker_geometry(el)
}

///|
/// The element that held the selection, kept so `refresh` can ask it again
/// without looking for the focused element. Holds an Accessibility reference
/// until `release` (or garbage collection).
pub struct SelectionTarget {
  priv element : Owned[Element]
}

///|
/// Let go of the element now. Later refreshes answer with nothing. Safe to
/// call more than once.
pub fn SelectionTarget::release(self : SelectionTarget) -> Unit {
  self.element.release()
}

///|
/// What `SelectionTarget::refresh` read.
pub struct Refresh {
  /// Where the selection is now, if the element still reports one.
  geometry : @core.SelectionGeometry?
  /// The app stopped answering, the element is gone or released, or
  /// Accessibility is not granted: capture the selection afresh.
  stopped : Bool
  /// Accessibility calls made.
  calls : Int32
}

///|
/// Read the selection again from the element it was captured in, for
/// following text as it scrolls. Takes at most about `deadline_s` plus one
/// 0.05 s call, and stops at the first call the app does not answer.
pub fn SelectionTarget::refresh(
  self : SelectionTarget,
  deadline_s~ : Double = refresh_deadline_s,
) -> Refresh {
  if self.element.is_released() ||
    !@ApplicationServices.ax_check_process_trusted() {
    return { geometry: None, stopped: true, calls: 0, }
  }
  let q = Query::new(deadline_s)
  let (geometry, _) = self.element.with_raw(el => q.geometry(el))
  { geometry, stopped: q.stopped, calls: q.calls, }
}

///|
/// What `selection` read.
pub struct Selection {
  /// Where the selection is, or `None` when nothing is selected or the app
  /// does not say.
  geometry : @core.SelectionGeometry?
  /// The focused element, with or without a selection. Release it when done.
  target : SelectionTarget?
  /// The app has a selection without exact bounds, and
  /// `AXEnhancedUserInterface` is now on to get them: refreshing over the next
  /// seconds should find exact bounds (Chromium takes about 2 s).
  awaiting_exact : Bool
  /// Accessibility calls made.
  calls : Int32
}

///|
let nothing : Selection = {
  geometry: None,
  target: None,
  awaiting_exact: false,
  calls: 0,
}

///|
/// The focused element of an app.
fn Query::focused_in(
  self : Query,
  app : Element,
) -> Owned[@Objc2Runtime.CFType]? {
  self.attribute(app, "AXFocusedUIElement").found()
}

///|
/// The focused element of whichever app has the keyboard, for the moments
/// when no app is frontmost.
fn Query::focused_anywhere(self : Query) -> Owned[@Objc2Runtime.CFType]? {
  let system = @ApplicationServices.axui_element_create_system_wide() catch {
    _ => None
  }
  guard system is Some(system) else { return None }
  system.with_raw(system => {
    // A timeout on the system-wide element is the default for the whole
    // process, so put that back (0) straight after.
    set_timeout(system, first_call_timeout_s)
    defer ignore(
      @ApplicationServices.axui_element_set_messaging_timeout(system, 0.0) catch {
        _ => @ApplicationServices.AXError::failure()
      },
    )
    self.focused_in(system)
  })
}

///|
fn pid_of(el : Element) -> Int32? {
  let pid : Ref[Int32] = { val: 0, }
  let err = @ApplicationServices.axui_element_get_pid(el, pid) catch {
    _ => return None
  }
  if err.0 == @ApplicationServices.kAXErrorSuccess && pid.val > 0 {
    Some(pid.val)
  } else {
    None
  }
}

///|
/// Where the selected text is in app `pid`, or in the frontmost app.
///
/// Reads `AXSelectedTextRange` bounds, then text-marker bounds (web views),
/// then falls back to the frames of the elements holding the selection's ends
/// (`approximate`). Nothing is read from this process, or before the user has
/// granted Accessibility.
///
/// Never waits much longer than `deadline_s`: it is checked between calls, and
/// each call has its own timeout (0.15 s for the app's first answers, then
/// 0.05 s).
///
/// Switches `AXManualAccessibility` on in the app (Electron). With
/// `allow_enhanced_ui`, also switches `AXEnhancedUserInterface` on in a
/// browser that has a selection but no bounds for it; see
/// `restore_enhanced_ui`.
pub fn selection(
  pid? : Int32,
  deadline_s~ : Double = selection_deadline_s,
  allow_enhanced_ui~ : Bool = true,
) -> Selection {
  guard @ApplicationServices.ax_check_process_trusted() else { return nothing }
  let pid = match pid {
    Some(_) => pid
    None =>
      @AppKit.NSWorkspace::shared_workspace()
      .frontmost_application()
      .map(app => app.process_identifier())
      .filter(pid => pid > 0)
  }
  let q = Query::new(deadline_s)
  let focused = match pid {
    Some(pid) => {
      guard pid > 0 && pid != own_pid() && app_element(pid) is Some(app) else {
        return nothing
      }
      app.with_raw(app => {
        set_timeout(app, first_call_timeout_s)
        ignore(q.enable_manual(app, pid))
        q.focused_in(app)
      })
    }
    None => q.focused_anywhere()
  }
  guard focused is Some(focused) else { return { ..nothing, calls: q.calls, } }
  focused.with_raw(raw => {
    guard Element::try_from_cftype(raw) is Some(el) else {
      return { ..nothing, calls: q.calls, }
    }
    // The app that was asked, when there is one: the element may report a
    // helper process of it.
    let pid = pid.unwrap_or(pid_of(el).unwrap_or(0))
    guard pid != own_pid() else { return { ..nothing, calls: q.calls, } }
    set_timeout(el, call_timeout_s)
    let (geometry, lacks_bounds) = q.geometry(el)
    let target = if q.stopped {
      None
    } else {
      @Objc2Runtime.CFRetained::retain(el).map(element => { element, })
    }
    let awaiting_exact = allow_enhanced_ui &&
      lacks_bounds &&
      !q.stopped &&
      q.ask_for_bounds(pid)
    { geometry, target, awaiting_exact, calls: q.calls, }
  })
}

///|
/// Switch `AXEnhancedUserInterface` on in an app that does not support the
/// gentler `AXManualAccessibility`. True while exact bounds are on their way.
fn Query::ask_for_bounds(self : Query, pid : Int32) -> Bool {
  guard pid > 0 && app_element(pid) is Some(app) else { return false }
  app.with_raw(app => {
    set_timeout(app, first_call_timeout_s)
    !self.enable_manual(app, pid) && self.enable_enhanced_ui(app, pid)
  })
}
