///|
test "a run with no time makes no call" {
  for deadline in [0.0, -1.0, @double.not_a_number] {
    let q = Query::new(deadline)
    assert_true(q.expired())
    let answer = q.copy(() => abort("must not be called"))
    assert_true(answer is Stopped)
    assert_eq(q.calls, 0)
    assert_true(q.stopped)
  }
  let q = Query::new(@double.infinity)
  assert_false(q.expired())
  assert_true(q.may_call())
}

///|
test "a run ends at an app that is not there" {
  // No process has this id, so the call fails without reaching anyone.
  let app = app_element(99999999).unwrap()
  let q = Query::new(5.0)
  app.with_raw(app => {
    set_timeout(app, call_timeout_s)
    assert_true(q.attribute(app, "AXRole") is Stopped)
    assert_true(q.attribute(app, "AXTitle") is Stopped)
  })
  assert_eq(q.calls, 1)
  assert_true(q.stopped)
}

///|
test "only a lost or refusing app ends a run, not a missing value" {
  for
    code in [
      @ApplicationServices.kAXErrorCannotComplete, @ApplicationServices.kAXErrorAPIDisabled,
      @ApplicationServices.kAXErrorInvalidUIElement, @ApplicationServices.kAXErrorNotImplemented,
    ] {
    assert_true(is_fatal(code))
  }
  for
    code in [
      @ApplicationServices.kAXErrorSuccess, @ApplicationServices.kAXErrorNoValue,
      @ApplicationServices.kAXErrorAttributeUnsupported, @ApplicationServices.kAXErrorParameterizedAttributeUnsupported,
      @ApplicationServices.kAXErrorIllegalArgument,
    ] {
    assert_false(is_fatal(code))
  }
}

///|
test "this process is never asked" {
  let own = own_pid()
  assert_true(
    selection(pid=own) is { geometry: None, target: None, calls: 0, .. },
  )
  assert_true(
    selection(pid=0) is { geometry: None, target: None, calls: 0, .. },
  )
  assert_eq(selected_text(pid=own), Unknown)
  assert_eq(selected_text(pid=0), Unknown)
  assert_true(element_at(50.0, 400.0, pid=own) is None)
  assert_true(element_at(50.0, 400.0, pid=-1) is None)
}

///|
test "a released target answers with nothing" {
  let target : SelectionTarget = { element: app_element(own_pid()).unwrap(), }
  target.release()
  target.release()
  assert_true(target.refresh() is { geometry: None, stopped: true, calls: 0, })
}

///|
test "restoring with nothing switched on is harmless" {
  assert_false(enhanced_ui_enabled(own_pid()))
  restore_enhanced_ui()
  restore_enhanced_ui()
}
