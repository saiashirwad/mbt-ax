///|
/// Where the selected text is on screen.
#derive(Eq, Debug)
pub(all) struct SelectionGeometry {
  /// Box around the whole selection.
  bounds : Rect
  /// The selection's last (lowest) line.
  last_line : Rect
  /// Height of the frame `last_line` was taken from. For exact geometry it is
  /// `last_line.h`; for approximate geometry it is the element's full height,
  /// so a caller can tell a paragraph from a whole page.
  last_line_source_h : Double
  /// True when the app gave no text bounds and the rectangles come from the
  /// frames of the elements holding the selection's two ends.
  approximate : Bool
}

///|
/// Geometry from bounds the app reported. `last_line` defaults to `bounds`
/// (a selection on one line).
pub fn SelectionGeometry::exact(
  bounds : Rect,
  last_line? : Rect,
) -> SelectionGeometry {
  let last_line = last_line.unwrap_or(bounds)
  { bounds, last_line, last_line_source_h: last_line.h, approximate: false, }
}

///|
/// Geometry guessed from the frames of the elements holding the selection's
/// start and end. One end is enough; with neither there is no guess.
pub fn SelectionGeometry::approximate(
  start : Rect?,
  end : Rect?,
) -> SelectionGeometry? {
  let (bounds, source) = match (start, end) {
    (Some(s), Some(e)) => (s.union(e), e)
    (None, Some(only)) | (Some(only), None) => (only, only)
    (None, None) => return None
  }
  Some({
    bounds,
    last_line: source.approx_last_line(),
    last_line_source_h: source.h,
    approximate: true,
  })
}
