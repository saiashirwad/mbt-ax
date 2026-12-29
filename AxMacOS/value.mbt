///|
/// Reading the CoreFoundation values Accessibility answers with. Every
/// decoder checks the value's type, so the AXError and CFNull placeholders in
/// a multi-attribute answer read as missing.

///|
/// Longest text kept from one attribute, in UTF-16 units.
let text_max : Int32 = 400

///|
/// Most AXDOMClassList entries kept.
let classes_max : Int64 = 24L

///|
fn cf_string(s : String) -> @Objc2Runtime.CFRetained[@CoreFoundation.CFString]? {
  @CoreFoundation.cfstring_from_string(s)
}

///|
fn read_u64(b : Bytes, off : Int32) -> UInt64 {
  let mut v = 0UL
  for i in 0..<8 {
    v = v | (b[off + i].to_uint64() << (8 * i))
  }
  v
}

///|
fn read_f64(b : Bytes, off : Int32) -> Double {
  read_u64(b, off).reinterpret_as_double()
}

///|
/// The `size` bytes of the C struct in an `AXValue` of type `kind`.
fn ax_value_bytes(
  cf : @Objc2Runtime.CFType,
  kind : @ApplicationServices.AXValueType,
  size : Int32,
) -> Bytes? {
  guard @ApplicationServices.AXValue::try_from_cftype(cf) is Some(value) else {
    return None
  }
  let buf = Bytes::make(size, b'\x00')
  let ok = @ApplicationServices.ax_value_get_value(value, kind, buf) catch {
    _ => false
  }
  if ok {
    Some(buf)
  } else {
    None
  }
}

///|
fn range_of(cf : @Objc2Runtime.CFType) -> (Int64, Int64)? {
  ax_value_bytes(cf, @ApplicationServices.AXValueType::cf_range(), 16).map(b => {
    (
      read_u64(b, 0).reinterpret_as_int64(),
      read_u64(b, 8).reinterpret_as_int64(),
    )
  })
}

///|
fn rect_of(cf : @Objc2Runtime.CFType) -> @core.Rect? {
  ax_value_bytes(cf, @ApplicationServices.AXValueType::cg_rect(), 32).map(b => {
    x: read_f64(b, 0),
    y: read_f64(b, 8),
    w: read_f64(b, 16),
    h: read_f64(b, 24),
  })
}

///|
/// The two doubles of a `CGPoint` or `CGSize`.
fn pair_of(
  cf : @Objc2Runtime.CFType,
  kind : @ApplicationServices.AXValueType,
) -> (Double, Double)? {
  ax_value_bytes(cf, kind, 16).map(b => (read_f64(b, 0), read_f64(b, 8)))
}

///|
fn make_range(
  location : Int64,
  length : Int64,
) -> @Objc2Runtime.CFRetained[@ApplicationServices.AXValue]? {
  guard @CoreFoundation.cf_data_create_mutable(16L) is Some(data) else {
    return None
  }
  data.with_raw(raw => {
    @CoreFoundation.cf_data_set_length(raw, 16L)
    let ptr = @CoreFoundation.cf_data_get_mutable_byte_ptr(raw)
    ptr.write_i64(location, offset=0L)
    ptr.write_i64(length, offset=8L)
    @ApplicationServices.ax_value_create(
      @ApplicationServices.AXValueType::cf_range(),
      ptr,
    ) catch {
      _ => None
    }
  })
}

///|
fn int_of(cf : @Objc2Runtime.CFType) -> Int64? {
  @CoreFoundation.CFNumber::try_from_cftype(cf).map(
    @CoreFoundation.cf_number_get_i64,
  )
}

///|
fn bool_of(cf : @Objc2Runtime.CFType) -> Bool? {
  @CoreFoundation.CFBoolean::try_from_cftype(cf).map(b => b.value())
}

///|
/// `s` cut to `text_max` units, never through a surrogate pair.
fn cut(s : String) -> String {
  if s.length() <= text_max {
    return s
  }
  let last = s.code_unit_at(text_max - 1).to_int()
  let end = if last >= 0xD800 && last <= 0xDBFF {
    text_max - 1
  } else {
    text_max
  }
  s.unsafe_substring(start=0, end~)
}

///|
/// A string or attributed string.
fn string_of(cf : @Objc2Runtime.CFType) -> String? {
  if @CoreFoundation.CFString::try_from_cftype(cf) is Some(s) {
    return Some(@CoreFoundation.cfstring_to_string(s))
  }
  @CoreFoundation.CFAttributedString::try_from_cftype(cf).map(a => {
    @CoreFoundation.cfstring_to_string(
      @CoreFoundation.cf_attributed_string_get_string(a),
    )
  })
}

///|
/// The same, cut to `text_max`; "" for anything else.
fn text_of(cf : @Objc2Runtime.CFType) -> String {
  cut(string_of(cf).unwrap_or(""))
}

///|
/// Finder names files by inode (`file:///.file/id=…`); this is the real path.
fn resolve_file_reference(url : @Foundation.NSURL) -> @Foundation.NSURL {
  if url.is_file_reference_url() && url.file_path_url() is Some(path) {
    path
  } else {
    url
  }
}

///|
/// A URL, or a string holding one, as text.
fn url_of(cf : @Objc2Runtime.CFType) -> String {
  if @CoreFoundation.CFURL::try_from_cftype(cf) is Some(cf_url) {
    guard @Foundation.NSURL::from_cf(cf_url) is Some(url) else { return "" }
    return cut(resolve_file_reference(url).absolute_string().unwrap_or(""))
  }
  let text = text_of(cf)
  if text.has_prefix("file:///.file/id=") &&
    @Foundation.NSURL::url_with_string(text) is Some(url) {
    cut(resolve_file_reference(url).absolute_string().unwrap_or(text))
  } else {
    text
  }
}

///|
fn classes_of(cf : @Objc2Runtime.CFType) -> Array[String] {
  guard @CoreFoundation.CFArray::try_from_cftype(cf) is Some(list) else {
    return []
  }
  let out : Array[String] = []
  for i in 0L..<@CoreFoundation.cf_array_count(list).min(classes_max) {
    if @CoreFoundation.cf_array_get_value(list, i) is Some(item) {
      out.push(text_of(item))
    }
  }
  out
}
