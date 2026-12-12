///|
fn[T : @Objc2Runtime.IsCFType, R] with_cf(v : Owned[T]?, f : (T) -> R) -> R {
  v.unwrap().with_raw(f)
}

///|
/// An `AXValue` holding the doubles of a CGRect, CGPoint or CGSize.
fn ax_doubles(
  kind : @ApplicationServices.AXValueType,
  values : Array[Double],
) -> Owned[@ApplicationServices.AXValue] {
  let size = (values.length() * 8).to_int64()
  let data = @CoreFoundation.cf_data_create_mutable(size).unwrap()
  data.with_raw(raw => {
    @CoreFoundation.cf_data_set_length(raw, size)
    let ptr = @CoreFoundation.cf_data_get_mutable_byte_ptr(raw)
    for i, v in values {
      ptr.write_i64(v.reinterpret_as_int64(), offset=(i * 8).to_int64())
    }
    (try! @ApplicationServices.ax_value_create(kind, ptr)).unwrap()
  })
}

///|
test "ranges and rectangles survive the trip through AXValue" {
  for range in [(0L, 1L), (1234L, 5678L), (-1L, 9007199254740993L)] {
    let back = with_cf(make_range(range.0, range.1), v => {
      range_of(v.as_cftype())
    })
    assert_eq(back, Some(range))
  }
  let rect = ax_doubles(@ApplicationServices.AXValueType::cg_rect(), [
    -1920.5, 30.25, 640.0, 21.0,
  ])
  rect.with_raw(v => {
    let cf = v.as_cftype()
    assert_eq(rect_of(cf), Some({ x: -1920.5, y: 30.25, w: 640.0, h: 21.0, }))
    // A value of another type never reads as this one.
    assert_eq(range_of(cf), None)
    assert_eq(pair_of(cf, @ApplicationServices.AXValueType::cg_size()), None)
    assert_eq(text_of(cf), "")
    assert_eq(int_of(cf), None)
  })
}

///|
test "text is read from plain and attributed strings and cut between characters" {
  let read = (s : String) => with_cf(cf_string(s), v => text_of(v.as_cftype()))
  assert_eq(read("Share 🙂"), "Share 🙂")
  assert_eq(read("a".repeat(400)).length(), 400)
  assert_eq(read("a".repeat(5000)).length(), 400)
  // Unit 400 is the first half of an emoji: both halves go.
  assert_eq(read("a".repeat(399) + "🙂"), "a".repeat(399))
  let attributed = @CoreFoundation.cf_attributed_string_from_str(b"Message")
  assert_eq(with_cf(attributed, v => text_of(v.as_cftype())), "Message")
}

///|
test "Finder's file references resolve to the real path, as URLs and as text" {
  let file = @Foundation.NSURL::file_url_with_path("moon.mod")
  let reference = file.file_reference_url().unwrap()
  let expected = reference.file_path_url().unwrap().absolute_string().unwrap()
  assert_true(expected.has_suffix("/moon.mod"))
  let cf = @Objc2Runtime.bridge_to_cf(reference)
  assert_eq(cf.with_raw(url_of), expected)
  let text = reference.absolute_string().unwrap()
  assert_true(text.has_prefix("file:///.file/id="))
  assert_eq(with_cf(cf_string(text), v => url_of(v.as_cftype())), expected)
  let page = "https://example.com/a?b=c"
  assert_eq(with_cf(cf_string(page), v => url_of(v.as_cftype())), page)
  // A reference to nothing stays as it came.
  let gone = "file:///.file/id=1.1"
  assert_eq(with_cf(cf_string(gone), v => url_of(v.as_cftype())), gone)
}

///|
fn ax_error_value() -> Owned[@ApplicationServices.AXValue] {
  let data = @CoreFoundation.cf_data_create_mutable(8L).unwrap()
  data.with_raw(raw => {
    @CoreFoundation.cf_data_set_length(raw, 8L)
    let ptr = @CoreFoundation.cf_data_get_mutable_byte_ptr(raw)
    ptr.write_i64(
      @ApplicationServices.kAXErrorAttributeUnsupported.to_int64(),
      offset=0L,
    )
    (try! @ApplicationServices.ax_value_create(
      @ApplicationServices.AXValueType::ax_error(),
      ptr,
    )).unwrap()
  })
}

///|
/// The answer to `names` with the given values. The rest alternate between
/// the two placeholders apps send for a missing one: CFNull and an AXError.
fn answer_to(
  names : Array[String],
  given : Map[String, @Objc2Runtime.CFType],
) -> Owned[@CoreFoundation.CFArray] {
  let null = @Objc2Runtime.bridge_to_cf(@Foundation.NSNull::null())
  let error = ax_error_value()
  let values = names.mapi((i, n) => {
    match given.get(n) {
      Some(v) => v
      None => if i % 2 == 0 { null.as_cftype() } else { error.as_cftype() }
    }
  })
  @CoreFoundation.cf_array_from_values(values).unwrap()
}

///|
test "a node reads its attributes by name and treats placeholders as missing" {
  let role = cf_string("AXButton").unwrap()
  let label = cf_string("Share").unwrap()
  let a = cf_string("composer").unwrap()
  let b = cf_string("tiptap").unwrap()
  let classes = @CoreFoundation.cf_array_from_values([
    a.as_cftype(),
    b.as_cftype(),
  ]).unwrap()
  let origin = ax_doubles(@ApplicationServices.AXValueType::cg_point(), [
    10.0, 20.0,
  ])
  let size = ax_doubles(@ApplicationServices.AXValueType::cg_size(), [
    30.0, 40.0,
  ])
  let frame = ax_doubles(@ApplicationServices.AXValueType::cg_rect(), [
    1.0, 2.0, 3.0, 4.0,
  ])
  let given : Map[String, @Objc2Runtime.CFType] = {
    "AXRole": role.as_cftype(),
    "AXDescription": label.as_cftype(),
    "AXDOMClassList": classes.as_cftype(),
    "AXPosition": origin.as_cftype(),
    "AXSize": size.as_cftype(),
  }
  let node = answer_to(full_names, given).with_raw(values => {
    decode_node(full_names, values)
  })
  assert_eq(node.role, "AXButton")
  assert_eq(node.description, "Share")
  assert_eq(node.title, "")
  assert_eq(node.url, "")
  assert_eq(node.classes, ["composer", "tiptap"])
  assert_eq(node.frame, Some({ x: 10.0, y: 20.0, w: 30.0, h: 40.0, }))
  // AXFrame wins over the two halves.
  given["AXFrame"] = frame.as_cftype()
  let node = answer_to(outline_names, given).with_raw(values => {
    decode_node(outline_names, values)
  })
  assert_eq(node.frame, Some({ x: 1.0, y: 2.0, w: 3.0, h: 4.0, }))
  // Not among the outline names, so not read.
  assert_eq(node.description, "")
  // An answer shorter than the question reads as missing.
  let none = @CoreFoundation.cf_mutable_array().unwrap()
  let empty : Owned[@CoreFoundation.CFArray] = none.cast_unchecked()
  let node = empty.with_raw(values => decode_node(full_names, values))
  assert_eq(node.role, "")
  assert_eq(node.frame, None)
}

///|
test "AXValue is asked for only where it can be the label" {
  let blank = {
    let none = @CoreFoundation.cf_mutable_array().unwrap()
    let empty : Owned[@CoreFoundation.CFArray] = none.cast_unchecked()
    empty.with_raw(values => decode_node(full_names, values))
  }
  assert_true(wants_value({ ..blank, role: "AXStaticText", }))
  assert_false(wants_value(blank))
  assert_false(wants_value({ ..blank, role: "AXTextArea", }))
  assert_false(wants_value({ ..blank, role: "AXWebArea", }))
  assert_false(wants_value({ ..blank, role: "AXTextField", title: "Name", }))
  assert_false(
    wants_value({ ..blank, role: "AXTextField", placeholder: "Search", }),
  )
}
