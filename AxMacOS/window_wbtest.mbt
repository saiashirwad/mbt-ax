///|
let test_levels : Levels = { cursor: 1000, menu_bar: 24, }

///|
fn win(
  pid : Int32,
  layer~ : Int32 = 0,
  owner~ : String = "App",
  alpha~ : Double = 1.0,
  x~ : Double = 0.0,
) -> Window {
  { pid, layer, owner, alpha, frame: { x, y: 0.0, w: 100.0, h: 100.0, }, }
}

///|
fn pids(windows : Array[Window], skip~ : Array[Int32] = []) -> Array[Int32] {
  owners_under(windows, 50.0, 50.0, skip_pids=skip, levels=test_levels).map(o => {
    o.pid
  })
}

///|
test "apps come front to back, once each, at their frontmost window" {
  let windows = [win(1, layer=25), win(2), win(1), win(3)]
  assert_eq(
    owners_under(windows, 50.0, 50.0, skip_pids=[], levels=test_levels),
    [{ pid: 1, layer: 25, }, { pid: 2, layer: 0, }, { pid: 3, layer: 0, }],
  )
}

///|
test "skipped, invisible, distant and pointer windows are passed over" {
  assert_eq(pids([win(1), win(2)], skip=[1]), [2])
  assert_eq(pids([win(1, alpha=0.0), win(2)]), [2])
  assert_eq(pids([win(1, x=200.0), win(2)]), [2])
  // The recorder's click halo and the window server's drawn pointer.
  assert_eq(pids([win(1, layer=1000), win(2)]), [2])
  assert_eq(pids([win(9, layer=1000, owner="Window Server"), win(2)]), [2])
}

///|
test "the menu bar hides what is below; other window server windows do not" {
  let menu_bar = win(9, layer=24, owner="Window Server")
  assert_eq(pids([menu_bar, win(2)]), [])
  assert_eq(pids([win(1, layer=101), menu_bar, win(2)]), [1])
  assert_eq(pids([win(9, layer=-5, owner="Window Server"), win(2)]), [2])
}

///|
test "at most eight apps are tried" {
  assert_eq(pids(Array::makei(20, i => win(i + 1))), [1, 2, 3, 4, 5, 6, 7, 8])
}

///|
test "a hit on only the window of an overlay passes through, a normal one stays" {
  let blank = answer_to([], {}).with_raw(v => decode_node([], v))
  let window = { ..blank, role: "AXWindow", }
  let button = { ..blank, role: "AXButton", }
  assert_true(is_overlay_miss(25, []))
  assert_true(is_overlay_miss(25, [window]))
  assert_true(is_overlay_miss(25, [{ ..blank, role: "AXApplication", }]))
  assert_false(is_overlay_miss(25, [button, window]))
  assert_false(is_overlay_miss(0, [window]))
}

///|
test "only a bare web area counts as an unbuilt page" {
  let blank = answer_to([], {}).with_raw(v => decode_node([], v))
  let page = { ..blank, role: "AXWebArea", }
  assert_true(is_unbuilt_page([page, { ..blank, role: "AXWindow", }]))
  assert_false(is_unbuilt_page([{ ..blank, role: "AXLink", }, page]))
  assert_false(is_unbuilt_page([]))
}

///|
test "the live window list reads without permission and leaves this process out" {
  for owner in window_owners_at(50.0, 400.0) {
    assert_true(owner.pid > 0 && owner.pid != own_pid())
  }
  assert_eq(window_owners_at(@double.not_a_number, 0.0), [])
  assert_eq(window_owners_at(-1.0e9, -1.0e9), [])
}
