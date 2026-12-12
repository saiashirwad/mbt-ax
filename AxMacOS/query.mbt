///|
/// One bounded run of Accessibility calls into another app. Two limits apply:
/// each element's own IPC timeout bounds every call on it, and a deadline for
/// the whole run is checked between calls. A run can therefore pass its
/// deadline by at most the one call in flight.

///|
/// IPC timeout (seconds) for calls on an element.
let call_timeout_s : Double = 0.05

///|
/// IPC timeout (seconds) for an app's first answer: the focused element, and
/// switching its accessibility tree on. Terminals take 38–49 ms for it.
let first_call_timeout_s : Double = 0.15

///|
/// Shortest IPC timeout set. It has to stay above zero: 0 means "use the
/// process default", which is 6 s.
let min_timeout_s : Double = 0.01

///|
type Element = @ApplicationServices.AXUIElement

///|
type Owned[T] = @Objc2Runtime.CFRetained[T]

///|
fn set_timeout(el : Element, seconds : Double) -> Unit {
  ignore(
    @ApplicationServices.axui_element_set_messaging_timeout(
      el,
      seconds.max(min_timeout_s),
    ) catch {
      _ => @ApplicationServices.AXError::failure()
    },
  )
}

///|
fn app_element(pid : Int32) -> Owned[Element]? {
  @ApplicationServices.axui_element_create_application(pid) catch {
    _ => None
  }
}

///|
fn own_pid() -> Int32 {
  @Foundation.NSProcessInfo::process_info().process_identifier()
}

///|
priv enum Answer[T] {
  Got(T)
  /// The element has no such value; the run goes on.
  Missing
  /// The app did not answer, or the deadline passed; the run is over.
  Stopped
}

///|
fn[T, R] Answer::and_then(self : Answer[T], f : (T) -> Answer[R]) -> Answer[R] {
  match self {
    Got(v) => f(v)
    Missing => Missing
    Stopped => Stopped
  }
}

///|
fn[T] Answer::found(self : Answer[T]) -> T? {
  if self is Got(v) {
    Some(v)
  } else {
    None
  }
}

///|
fn[T] answer(v : T?) -> Answer[T] {
  match v {
    Some(v) => Got(v)
    None => Missing
  }
}

///|
priv struct Query {
  deadline : Double
  mut calls : Int32
  mut stopped : Bool
}

///|
/// `deadline_s` seconds from now. Zero, a negative number or NaN leave no time
/// at all; infinity leaves only the per-call timeouts.
fn Query::new(deadline_s : Double) -> Query {
  let deadline_s = if deadline_s > 0.0 { deadline_s } else { 0.0 }
  {
    deadline: @QuartzCore.ca_current_media_time() + deadline_s,
    calls: 0,
    stopped: false,
  }
}

///|
fn Query::left(self : Query) -> Double {
  self.deadline - @QuartzCore.ca_current_media_time()
}

///|
fn Query::expired(self : Query) -> Bool {
  self.stopped || self.left() <= 0.0
}

///|
/// Whether another call may be made; ends the run when it may not.
fn Query::may_call(self : Query) -> Bool {
  if self.expired() {
    self.stopped = true
  }
  !self.stopped
}

///|
/// Errors after which asking the same app again is pointless.
fn is_fatal(code : Int32) -> Bool {
  code == @ApplicationServices.kAXErrorCannotComplete ||
  code == @ApplicationServices.kAXErrorAPIDisabled ||
  code == @ApplicationServices.kAXErrorInvalidUIElement ||
  code == @ApplicationServices.kAXErrorNotImplemented
}

///|
/// Count and make one copying call, sorting its result.
fn Query::copy(
  self : Query,
  call : () -> Owned[@Objc2Runtime.CFType]? raise @Objc2Runtime.CocoaError,
) -> Answer[Owned[@Objc2Runtime.CFType]] {
  guard self.may_call() else { return Stopped }
  self.calls += 1
  let value = call() catch {
    _ => {
      self.stopped = true
      return Stopped
    }
  }
  match value {
    Some(v) => Got(v)
    None =>
      if is_fatal(@Objc2Runtime.last_status()) {
        self.stopped = true
        Stopped
      } else {
        Missing
      }
  }
}

///|
fn Query::attribute(
  self : Query,
  el : Element,
  name : String,
) -> Answer[Owned[@Objc2Runtime.CFType]] {
  guard cf_string(name) is Some(name) else { return Missing }
  name.with_raw(name => {
    self.copy(() => {
      @ApplicationServices.axui_element_copy_attribute_value(el, name)
    })
  })
}

///|
fn[P : @Objc2Runtime.IsCFType] Query::attribute_for(
  self : Query,
  el : Element,
  name : String,
  param : P,
) -> Answer[Owned[@Objc2Runtime.CFType]] {
  guard cf_string(name) is Some(name) else { return Missing }
  name.with_raw(name => {
    self.copy(() => {
      @ApplicationServices.axui_element_copy_parameterized_attribute_value(
        el, name, param,
      )
    })
  })
}

///|
/// Set a boolean attribute of an app; `None` when the app did not answer (the
/// run is then over), else the AXError.
fn Query::set_flag(
  self : Query,
  app : Element,
  name : String,
  on : Bool,
) -> Int32? {
  guard cf_string(name) is Some(name) else {
    return Some(@ApplicationServices.kAXErrorFailure)
  }
  self.calls += 1
  let err = name.with_raw(name => set_flag(app, name, on))
  if err == @ApplicationServices.kAXErrorCannotComplete ||
    err == @ApplicationServices.kAXErrorAPIDisabled {
    self.stopped = true
    None
  } else {
    Some(err)
  }
}

///|
fn set_flag(app : Element, name : @CoreFoundation.CFString, on : Bool) -> Int32 {
  let err = @ApplicationServices.axui_element_set_attribute_value(
    app,
    name,
    @CoreFoundation.cf_boolean(on),
  ) catch {
    _ => @ApplicationServices.AXError::cannot_complete()
  }
  err.0
}
