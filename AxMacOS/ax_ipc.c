/* The three blocking system calls whose generated objc2 bindings keep the
 * MoonBit lock held while they wait on another process. Each one releases it
 * around the call only, so a slow app cannot stall MoonBit callbacks on other
 * threads. Nothing here touches the MoonBit heap. */

#include <ApplicationServices/ApplicationServices.h>
#include <moonbit.h>
#include <stdint.h>

extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);

/* +1 element at (x, y) of `app`, or NULL. */
MOONBIT_FFI_EXPORT
void *mbt_ax_copy_element_at(void *app, double x, double y) {
  AXUIElementRef element = NULL;
  int32_t lock = objc2_gil_release();
  AXError err = AXUIElementCopyElementAtPosition((AXUIElementRef)app, (float)x,
                                                 (float)y, &element);
  if (err != kAXErrorSuccess && element != NULL) {
    CFRelease(element);
    element = NULL;
  }
  objc2_gil_restore(lock);
  return (void *)element;
}

/* +1 array of the named attributes' values, in order (an AXError value or
 * CFNull where the element lacks one), or NULL. */
MOONBIT_FFI_EXPORT
void *mbt_ax_copy_attributes(void *element, void *names) {
  CFArrayRef values = NULL;
  int32_t lock = objc2_gil_release();
  AXError err = AXUIElementCopyMultipleAttributeValues(
      (AXUIElementRef)element, (CFArrayRef)names, 0, &values);
  if (err != kAXErrorSuccess && values != NULL) {
    CFRelease(values);
    values = NULL;
  }
  objc2_gil_restore(lock);
  return (void *)values;
}

/* +1 array of on-screen window descriptions, front to back, or NULL. */
MOONBIT_FFI_EXPORT
void *mbt_ax_copy_windows(void) {
  int32_t lock = objc2_gil_release();
  CFArrayRef windows = CGWindowListCopyWindowInfo(
      kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
  objc2_gil_restore(lock);
  return (void *)windows;
}
