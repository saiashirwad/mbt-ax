///|
/// The selected text itself, for telling when the selection changes.

///|
/// What `selected_text` read.
#derive(Eq, Debug)
pub(all) enum SelectedText {
  /// This text is selected.
  Text(String)
  /// The app says that nothing is selected.
  Empty
  /// The app does not say, or did not answer in time.
  Unknown
}

///|
/// Overall limit (seconds) for `selected_text`.
let selected_text_deadline_s : Double = 0.15

///|
/// How far above the focused element to look for its web page.
let page_climb_max : Int32 = 24

///|
/// Most elements looked at to find a window's web page: an app's shell has
/// about a dozen above it.
let page_search_max : Int32 = 60

///|
fn read_string(answer : Answer[Owned[@Objc2Runtime.CFType]]) -> Answer[String] {
  answer.and_then(cf => {
    match cf.with_raw(string_of) {
      Some(s) => Got(s)
      None => Missing
    }
  })
}

///|
/// The selection of the web page `el` is in, by text markers. `Missing` when
/// `el` knows no markers, so it is not in a page.
fn Query::marked_text(self : Query, el : Element) -> Answer[String] {
  self
  .attribute(el, "AXSelectedTextMarkerRange")
  .and_then(markers => {
    markers.with_raw(raw => {
      read_string(self.attribute_for(el, "AXStringForTextMarkerRange", raw))
    })
  })
}

///|
/// `marked_text` of `el`, or of the nearest element above it that has markers.
fn Query::page_text(
  self : Query,
  el : Element,
  climb : Int32,
) -> Answer[String] {
  match self.marked_text(el) {
    Missing if climb > 0 =>
      self
      .attribute(el, "AXParent")
      .and_then(parent => {
        parent.with_raw(raw => {
          guard Element::try_from_cftype(raw) is Some(up) else {
            return Missing
          }
          set_timeout(up, call_timeout_s)
          self.page_text(up, climb - 1)
        })
      })
    answer => answer
  }
}

///|
/// The selection of the first web page in `el` (a window), depth first.
/// `budget` is how many more elements may be looked at.
fn Query::find_page_text(
  self : Query,
  el : Element,
  budget : Ref[Int32],
) -> Answer[String] {
  guard budget.val > 0 else { return Missing }
  budget.val -= 1
  set_timeout(el, call_timeout_s)
  if read_string(self.attribute(el, "AXRole")) is Got("AXWebArea") {
    return self.marked_text(el)
  }
  self
  .attribute(el, "AXChildren")
  .and_then(children => {
    children.with_raw(raw => {
      guard @CoreFoundation.CFArray::try_from_cftype(raw) is Some(list) else {
        return Missing
      }
      for i in 0L..<@CoreFoundation.cf_array_count(list) {
        guard @CoreFoundation.cf_array_get_value(list, i) is Some(item) &&
          Element::try_from_cftype(item) is Some(child) else {
          continue
        }
        match self.find_page_text(child, budget) {
          Missing => ()
          answer => return answer
        }
      }
      Missing
    })
  })
}

///|
/// The text selected in the focused element `el`, or in its web page. A page
/// is asked even when the element answers with nothing: Chromium's focused
/// element has no text for a selection that ends outside it, as the triple
/// click on a paragraph makes.
fn Query::text(self : Query, el : Element) -> SelectedText {
  // A web area's markers describe the whole selection, even when the focused
  // child text field reports its own (empty) range.
  match self.page_text(el, page_climb_max) {
    Got("") => return Empty
    Got(text) => return Text(text)
    Stopped => return Unknown
    Missing => ()
  }
  match read_string(self.attribute(el, "AXSelectedText")) {
    Got(text) if !text.is_empty() => Text(text)
    Got(_) => {
      // Native text fields do not have text-marker selections. Count empty
      // only for a real caret inside nonempty text.
      guard self.attribute(el, "AXNumberOfCharacters") is Got(count) &&
        count.with_raw(int_of) is Some(count) &&
        count > 0L &&
        self.attribute(el, "AXSelectedTextRange") is Got(range) &&
        range.with_raw(range_of) is Some((_, 0L)) else {
        return Unknown
      }
      Empty
    }
    Stopped => Unknown
    Missing => Unknown
  }
}
}

///|
/// The text selected in app `pid`, or in the frontmost app.
///
/// Switches `AXManualAccessibility` on in the app (Electron), as `selection`
/// does. Nothing is read from this process, or before the user has granted
/// Accessibility. Takes at most about `deadline_s` plus one call.
pub fn selected_text(
  pid? : Int32,
  deadline_s~ : Double = selected_text_deadline_s,
) -> SelectedText {
  guard @ApplicationServices.ax_check_process_trusted() else { return Unknown }
  let pid = match pid {
    Some(pid) => pid
    None =>
      @AppKit.NSWorkspace::shared_workspace()
      .frontmost_application()
      .map_or(0, app => app.process_identifier())
  }
  guard pid > 0 && pid != own_pid() && app_element(pid) is Some(app) else {
    return Unknown
  }
  let q = Query::new(deadline_s)
  let focused = app.with_raw(app => {
    set_timeout(app, first_call_timeout_s)
    ignore(q.enable_manual(app, pid))
    q.focused_in(app)
  })
  guard focused is Some(focused) else {
    // A page whose text was clicked can be left with nothing focused.
    let page = app.with_raw(app => {
      q
      .attribute(app, "AXFocusedWindow")
      .and_then(window => {
        window.with_raw(raw => {
          guard Element::try_from_cftype(raw) is Some(window) else {
            return Missing
          }
          q.find_page_text(window, { val: page_search_max, })
        })
      })
    })
    return match page {
      Got("") => Empty
      Got(text) => Text(text)
      Stopped => Unknown
      Missing => Unknown
    }
  }
  focused.with_raw(raw => {
    guard Element::try_from_cftype(raw) is Some(el) else { return Unknown }
    set_timeout(el, call_timeout_s)
    q.text(el)
  })
}
