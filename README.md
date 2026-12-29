# mbt-ax

Where the selected text is on screen, and what is under a point, read from other macOS apps over Accessibility. For MoonBit.

| Package | Targets | What it holds |
| --- | --- | --- |
| `saiashirwad/ax/AxCore` | native, js | `Rect`, `SelectionGeometry` and `Node`: plain data and the geometry on it |
| `saiashirwad/ax/AxMacOS` | native (macOS) | Reading them from a running app |

It only reads: geometry, labels and the selected text. It does not prompt for permission, change the selection, move focus, or send input.

## Use

Your app needs the Accessibility permission (`@ApplicationServices.ax_check_process_trusted(prompt=true)` asks for it). Without it every call answers with nothing.

```moonbit
// The frontmost app's selection. Pass pid~ for another app.
let found = @ax.selection()
if found.geometry is Some(g) {
  show_note_below(g.last_line, guessed=g.approximate)
}

// Follow the text as it scrolls: asks the same element again, without looking
// for the focused one.
if found.target is Some(target) {
  let again = target.refresh()
  // again.geometry, or again.stopped when it is time for a new selection()
  target.release()
}

// The text itself: Text, Empty, or Unknown when the app does not say.
let text = @ax.selected_text()

// The button, link or file under a point, with its ancestors up to the window.
if @ax.element_at(640.0, 400.0) is Some(hit) {
  let leaf = hit.chain[0]
  println("\{hit.app}: \{leaf.role_description} \{leaf.title}")
}

// Before quitting.
@ax.restore_enhanced_ui()
```

Coordinates are points from the top left of the primary screen, y down. AppKit's `y` is `primary_screen_height - y - h`.

`examples/inspect` prints both from a terminal:

```
moon run --target native examples/inspect -- selection [PID]
moon run --target native examples/inspect -- element X Y [PID]
```

## Selection bounds

`selection` takes the first answer the app gives:

1. Character-range bounds (`AXBoundsForRange`), with the last line worked out from the line numbers. Native text views.
2. Text-marker bounds (`AXBoundsForTextMarkerRange`). Web views. These cover the whole selection, so `last_line` is the same box.
3. The frames of the elements holding the selection's two ends, with `approximate` set. `last_line_source_h` is the height of the element `last_line` came from; a very tall one is a page, not a paragraph, and the line may be far from the text.

## Electron and Chromium

These build their accessibility tree only when asked.

- **`AXManualAccessibility`** (Electron) is switched on once per app and left on.
- **`AXEnhancedUserInterface`** (Chromium browsers) is switched on once per app, only when a selection has no bounds or the page has no tree yet, and only if `AXManualAccessibility` is not supported. It also changes how the app's windows animate. Pass `allow_enhanced_ui=false` to leave it alone, and call `restore_enhanced_ui` before quitting to put it back. A process that crashes does not put it back.

Chromium takes about two seconds to answer differently. `Selection::awaiting_exact` says to keep refreshing; a hit-test answers with the whole page until then.

## Time limits

A hung app cannot hold the caller for long. Every call into an app has its own timeout, and a deadline for the whole operation is checked between calls, so it can be passed by one call's timeout at most.

| Operation | Deadline | Timeout for each call |
| --- | --- | --- |
| `selection` | 0.3 s | 0.15 s for the app's first answers, then 0.05 s |
| `SelectionTarget::refresh` | 0.15 s | 0.05 s |
| `element_at` | 0.15 s | 0.25 s for the hit-test, or the time left; 0.05 s for the rest |
| `restore_enhanced_ui` | none | 0.15 s per app still running |

`deadline_s` changes the deadline. Infinity removes it and leaves the timeouts, at most 8 apps and 30 elements in each; zero, negative or NaN make no calls.

`element_at` never asks the calling process, whose main thread would be waiting for itself. A selection in the calling process reads as nothing. `skip_pids` leaves out other apps, such as your own helpers.

Call everything from the main thread. The calls that wait on another app release the MoonBit lock, so callbacks on other threads keep running. Three of them are in a small C file (`AxMacOS/ax_ipc.c`) because their generated objc2 bindings do not.

## Limits

- Apps that draw their own content, such as canvas apps, give no bounds, or one big element.
- A hit-test of an app that does not answer moves on to the app behind it.
- State for each app is kept by process id for the life of the process. If macOS gives a dead app's id to a new one, the new app is treated as already asked.
- The tests need no permission, so they do not read other apps: they cover decoding, window order, time limits and the calling-process guard. Check changes to the app-facing calls with `examples/inspect`.

## Develop

```
moon run - fetch-vendor < dev.mbtx   # once: pinned opraying/objc2, about 10 minutes
moon run dev.mbtx check
```

As a dependency, add the checkout and `opraying/mbt-objc2` (the commit in `dev.mbtx`) to your `moon.work`. Neither is on mooncakes.io yet.

Taken from [Sendpoint](https://github.com/saiashirwad/sendpoint), which uses it to place notes beside passages and interface elements. MIT.
