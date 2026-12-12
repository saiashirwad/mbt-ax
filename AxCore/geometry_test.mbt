///|
test "approximate geometry handles single-line and multi-line element frames" {
  // Under 30 pt tall: bounds and last line are both the frame.
  let short : @AxCore.Rect = { x: 100.0, y: 200.0, w: 240.0, h: 21.0, }
  assert_eq(
    @AxCore.SelectionGeometry::approximate(Some(short), Some(short)),
    Some({
      bounds: short,
      last_line: short,
      last_line_source_h: 21.0,
      approximate: true,
    }),
  )
  // Taller: the last line is a 20 pt strip at the bottom edge.
  let tall : @AxCore.Rect = { x: 467.0, y: 232.0, w: 1061.0, h: 73.0, }
  assert_eq(
    @AxCore.SelectionGeometry::approximate(Some(tall), Some(tall)),
    Some({
      bounds: tall,
      last_line: { x: 467.0, y: 285.0, w: 1061.0, h: 20.0, },
      last_line_source_h: 73.0,
      approximate: true,
    }),
  )
  // Exactly 30 pt takes the strip.
  let boundary : @AxCore.Rect = { x: 10.0, y: 50.0, w: 120.0, h: 30.0, }
  assert_eq(boundary.approx_last_line(), {
    x: 10.0,
    y: 60.0,
    w: 120.0,
    h: 20.0,
  })
}

///|
test "approximate geometry joins distinct ends and works from either one" {
  let start : @AxCore.Rect = { x: 120.0, y: 100.0, w: 300.0, h: 22.0, }
  let end : @AxCore.Rect = { x: 80.0, y: 180.0, w: 400.0, h: 48.0, }
  let end_line : @AxCore.Rect = { x: 80.0, y: 208.0, w: 400.0, h: 20.0, }
  assert_eq(
    @AxCore.SelectionGeometry::approximate(Some(start), Some(end)),
    Some({
      bounds: { x: 80.0, y: 100.0, w: 400.0, h: 128.0, },
      last_line: end_line,
      last_line_source_h: 48.0,
      approximate: true,
    }),
  )
  assert_eq(
    @AxCore.SelectionGeometry::approximate(Some(start), None),
    Some({
      bounds: start,
      last_line: start,
      last_line_source_h: 22.0,
      approximate: true,
    }),
  )
  assert_eq(
    @AxCore.SelectionGeometry::approximate(None, Some(end)),
    Some({
      bounds: end,
      last_line: end_line,
      last_line_source_h: 48.0,
      approximate: true,
    }),
  )
  assert_eq(@AxCore.SelectionGeometry::approximate(None, None), None)
}

///|
test "exact geometry uses the bounds as the last line unless given one" {
  let bounds : @AxCore.Rect = { x: 10.0, y: 20.0, w: 300.0, h: 60.0, }
  let line : @AxCore.Rect = { x: 10.0, y: 60.0, w: 80.0, h: 20.0, }
  let one = @AxCore.SelectionGeometry::exact(bounds)
  assert_eq(one.last_line, bounds)
  assert_eq(one.last_line_source_h, 60.0)
  assert_false(one.approximate)
  let many = @AxCore.SelectionGeometry::exact(bounds, last_line=line)
  assert_eq(many.last_line, line)
  assert_eq(many.last_line_source_h, 20.0)
}

///|
test "has_area rejects the rectangles apps send for text they cannot locate" {
  let r : @AxCore.Rect = { x: 1.0, y: 2.0, w: 3.0, h: 4.0, }
  assert_true(r.has_area())
  assert_true({ ..r, x: -1920.0, y: -200.0, }.has_area())
  assert_false({ ..r, w: 1.0, }.has_area())
  assert_false({ ..r, h: 0.0, }.has_area())
  assert_false({ ..r, w: -5.0, }.has_area())
  assert_false({ ..r, x: @double.not_a_number, }.has_area())
  assert_false({ ..r, h: @double.infinity, }.has_area())
}

///|
test "contains leaves out the right and bottom edges" {
  let r : @AxCore.Rect = { x: 10.0, y: 20.0, w: 30.0, h: 40.0, }
  assert_true(r.contains(10.0, 20.0))
  assert_true(r.contains(39.5, 59.5))
  assert_false(r.contains(40.0, 30.0))
  assert_false(r.contains(20.0, 60.0))
  assert_false(r.contains(9.9, 30.0))
  assert_false(r.contains(@double.not_a_number, 30.0))
}
