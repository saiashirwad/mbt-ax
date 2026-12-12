///|
/// What one Accessibility element says about itself. A missing attribute is
/// an empty string; text is cut to 400 UTF-16 units and `classes` to 24.
#derive(Eq, Debug)
pub(all) struct Node {
  /// AXRole, e.g. `AXButton`.
  role : String
  subrole : String
  /// AXRoleDescription, e.g. `button`.
  role_description : String
  /// AXDescription (a web page's `aria-label`).
  description : String
  title : String
  /// AXValue when it is text and nothing else labels the element. Never read
  /// for text areas and web pages, whose value is the whole document.
  value : String
  /// AXPlaceholderValue.
  placeholder : String
  /// AXHelp (tooltip).
  help : String
  /// AXIdentifier (set by the app's developer).
  identifier : String
  /// AXDOMIdentifier (HTML `id`).
  dom_id : String
  /// AXDOMClassList.
  classes : Array[String]
  /// AXURL. Finder's file-reference URLs are resolved to the real path.
  url : String
  /// AXDocument (windows), resolved like `url`.
  document : String
  filename : String
  /// AXFrame, or AXPosition with AXSize; `None` when it covers nothing.
  frame : Rect?
}
