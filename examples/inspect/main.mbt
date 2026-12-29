///|
/// Prints what Accessibility says about the selected text or the element at a
/// point. Read-only: nothing is focused, pressed or moved. The terminal (or
/// whatever runs this) needs the Accessibility permission.

///|
let usage =
  #|usage:
  #|  inspect selection [PID]     selected text in an app (default: frontmost)
  #|  inspect element X Y [PID]   element at a point (top-left origin)

///|
fn rect(r : @core.Rect) -> String {
  "\{r.x},\{r.y} \{r.w}x\{r.h}"
}

///|
fn print_selection(pid : Int32?) -> Unit {
  let found = @ax.selection(pid?)
  match found.geometry {
    Some(g) => {
      let kind = if g.approximate { "approximate" } else { "exact" }
      println("\{kind} bounds=\{rect(g.bounds)} last_line=\{rect(g.last_line)}")
    }
    None => println("no selection bounds")
  }
  match @ax.selected_text(pid?) {
    Text(text) => println("text \{text.escape()}")
    Empty => println("nothing selected")
    Unknown => println("the app does not say what is selected")
  }
  println("calls=\{found.calls} awaiting_exact=\{found.awaiting_exact}")
  if found.target is Some(target) {
    let again = target.refresh()
    println("refresh calls=\{again.calls} stopped=\{again.stopped}")
    target.release()
  }
}

///|
fn print_element(x : Double, y : Double, pid : Int32?) -> Unit {
  guard @ax.element_at(x, y, pid?) is Some(hit) else {
    println("no element")
    return
  }
  println(
    "\{hit.app} (pid \{hit.pid}) calls=\{hit.calls} elapsed_ms=\{hit.elapsed_ms}",
  )
  for node in hit.chain {
    let label = [node.description, node.title, node.placeholder, node.value]
      .iter()
      .find_first(s => !s.is_empty())
      .unwrap_or("")
    println("  \{node.role} \{label.escape()} \{node.frame.map_or("", rect)}")
  }
}

///|
fn main {
  let args = @env.args()[1:].to_owned()
  try {
    match args {
      ["selection"] => print_selection(None)
      ["selection", pid] => print_selection(Some(@string.parse_int(pid)))
      ["element", x, y, .. rest] if rest.length() <= 1 =>
        print_element(
          @string.parse_double(x),
          @string.parse_double(y),
          if rest is [pid] {
            Some(@string.parse_int(pid))
          } else {
            None
          },
        )
      _ => println(usage)
    }
  } catch {
    _ => println(usage)
  }
  @ax.restore_enhanced_ui()
}
