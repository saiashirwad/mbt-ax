///|
/// A screen rectangle in points, with the origin at the top left of the
/// primary screen and y growing downwards (Accessibility coordinates).
#derive(Eq, Debug)
pub(all) struct Rect {
  x : Double
  y : Double
  w : Double
  h : Double
}

///|
/// Elements shorter than this (points) count as one line of text.
let single_line_max_h : Double = 30.0

///|
/// Height (points) of the strip taken as the last line of a taller element.
let last_line_h : Double = 20.0

///|
fn finite(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
/// Whether the rectangle is finite and covers something. Apps answer with
/// empty or 1 pt wide rectangles for text they cannot locate.
pub fn Rect::has_area(self : Rect) -> Bool {
  finite(self.x) &&
  finite(self.y) &&
  finite(self.w) &&
  finite(self.h) &&
  self.w > 1.0 &&
  self.h > 0.0
}

///|
/// Whether `(x, y)` is inside; the right and bottom edges are outside.
pub fn Rect::contains(self : Rect, x : Double, y : Double) -> Bool {
  x >= self.x && x < self.x + self.w && y >= self.y && y < self.y + self.h
}

///|
/// The smallest rectangle holding both.
pub fn Rect::union(self : Rect, other : Rect) -> Rect {
  let left = self.x.min(other.x)
  let top = self.y.min(other.y)
  let right = (self.x + self.w).max(other.x + other.w)
  let bottom = (self.y + self.h).max(other.y + other.h)
  { x: left, y: top, w: right - left, h: bottom - top, }
}

///|
/// A guess at the last line of text in an element with this frame: the whole
/// frame when it is under 30 pt tall, else the bottom 20 pt.
pub fn Rect::approx_last_line(self : Rect) -> Rect {
  if self.h < single_line_max_h {
    self
  } else {
    { ..self, y: self.y + self.h - last_line_h, h: last_line_h, }
  }
}
