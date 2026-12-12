///|
/// Apps that build their accessibility tree only when asked. Electron listens
/// for `AXManualAccessibility`, which exists for this, so it is set freely.
/// Chromium browsers listen for `AXEnhancedUserInterface`, which also changes
/// how the app's windows animate and resize, so it is set only for an app that
/// needs it and put back by `restore_enhanced_ui`.

///|
/// Whether each app already asked supports `AXManualAccessibility`, by pid.
let manual_support : Map[Int32, Bool] = Map([])

///|
priv enum EnhancedUi {
  /// On before this process asked, or refused: not ours to put back.
  LeftAlone
  /// Switched on by this process; holds the value to put back.
  SwitchedOn(Bool)
}

///|
/// Apps whose `AXEnhancedUserInterface` has been dealt with, by pid.
let enhanced_ui : Map[Int32, EnhancedUi] = Map([])

///|
/// Switch `AXManualAccessibility` on, once per pid. True when the app supports
/// it. Ends the run if the app does not answer.
fn Query::enable_manual(self : Query, app : Element, pid : Int32) -> Bool {
  if manual_support.get(pid) is Some(supported) {
    return supported
  }
  guard self.may_call() else { return false }
  match self.set_flag(app, "AXManualAccessibility", true) {
    None => false
    Some(err) => {
      let supported = err == @ApplicationServices.kAXErrorSuccess
      manual_support[pid] = supported
      supported
    }
  }
}

///|
/// Switch `AXEnhancedUserInterface` on, once per pid. True while this process
/// has it on, so better answers are on their way.
fn Query::enable_enhanced_ui(self : Query, app : Element, pid : Int32) -> Bool {
  let name = "AXEnhancedUserInterface"
  if enhanced_ui.get(pid) is Some(state) {
    return state is SwitchedOn(_)
  }
  let read = () => {
    self
    .attribute(app, name)
    .and_then(cf => cf.with_raw(raw => answer(bool_of(raw))))
  }
  let before = match read() {
    Stopped => return false
    Missing => None
    Got(on) => Some(on)
  }
  if before is Some(true) {
    enhanced_ui[pid] = LeftAlone
    return false
  }
  guard self.may_call() else { return false }
  guard self.set_flag(app, name, true) is Some(err) else { return false }
  // Chromium switches it on and still answers NotImplemented. Believe that
  // when the app had the attribute before, or now reads it back as on.
  let on = err == @ApplicationServices.kAXErrorSuccess ||
    (
      err == @ApplicationServices.kAXErrorNotImplemented &&
      (before is Some(false) || read() is Got(true))
    )
  enhanced_ui[pid] = if on {
    SwitchedOn(before.unwrap_or(false))
  } else {
    LeftAlone
  }
  on
}

///|
/// Whether this process has `AXEnhancedUserInterface` switched on in `pid`.
pub fn enhanced_ui_enabled(pid : Int32) -> Bool {
  enhanced_ui.get(pid) is Some(SwitchedOn(_))
}

///|
/// Put `AXEnhancedUserInterface` back to its earlier value in every app where
/// this process switched it on. Call it before the process quits. Apps that
/// have quit are skipped; each remaining one takes at most 0.15 s.
pub fn restore_enhanced_ui() -> Unit {
  let states = enhanced_ui.to_array()
  enhanced_ui.clear()
  guard cf_string("AXEnhancedUserInterface") is Some(name) else { return }
  for entry in states {
    guard entry is (pid, SwitchedOn(before)) else { continue }
    guard @AppKit.NSRunningApplication::running_application_with_process_identifier(
        pid,
      )
      is Some(running) &&
      !running.is_terminated() else {
      continue
    }
    guard app_element(pid) is Some(app) else { continue }
    app.with_raw(app => {
      set_timeout(app, first_call_timeout_s)
      name.with_raw(name => ignore(set_flag(app, name, before)))
    })
  }
}
