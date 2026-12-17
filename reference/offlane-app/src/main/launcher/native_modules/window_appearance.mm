// Gives one window macOS's dark appearance while the rest of the app stays
// light. Electron can only set that for the whole app (nativeTheme).
// It also rounds a window's corners as continuous curves, which Electron
// can't: its own rounded corners are the system's, of a fixed radius.
// Build it with `npm run build:window-appearance`; the result,
// window_appearance.node, is committed beside this file.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <node_api.h>
// The window a native handle names: a Buffer holding its NSView pointer.
static NSWindow *WindowOf(napi_env env, napi_value handle) {
  void *data = nullptr; size_t length = 0; bool isBuffer = false;
  if (napi_is_buffer(env, handle, &isBuffer) != napi_ok || !isBuffer) return nil;
  if (napi_get_buffer_info(env, handle, &data, &length) != napi_ok || length != sizeof(void *)) return nil;
  NSView *view = (__bridge NSView *)*reinterpret_cast<void **>(data);
  return view.window;
}
static napi_value SetDark(napi_env env, napi_callback_info info) {
  size_t argc = 1; napi_value argv[1];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  napi_value done; napi_get_boolean(env, false, &done);
  if (argc < 1) return done;
  NSWindow *window = WindowOf(env, argv[0]);
  if (!window || !NSThread.isMainThread) return done;
  window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
  napi_get_boolean(env, true, &done); return done;
}
// Clips a view, and all it holds, to a continuous corner of this radius.
static void Round(NSView *view, CGFloat radius) {
  view.wantsLayer = YES;
  view.layer.cornerRadius = radius;
  view.layer.cornerCurve = kCACornerCurveContinuous;
  view.layer.masksToBounds = YES;
}
// Every material view under this one: Electron puts the window's vibrancy
// in one, below the page.
static void RoundMaterials(NSView *view, CGFloat radius, int *found) {
  for (NSView *child in view.subviews) {
    if ([child isKindOfClass:NSVisualEffectView.class]) {
      // Its own mask would draw the system's corner over this one.
      ((NSVisualEffectView *)child).maskImage = nil;
      Round(child, radius);
      *found += 1;
    }
    RoundMaterials(child, radius, found);
  }
}
// Takes a window's native handle and a radius in points; whether its
// material was found and rounded. The window's content is clipped to the
// same corner, so the page's tint doesn't square it off, and its shadow is
// worked out again for the new shape.
static napi_value SetCorner(napi_env env, napi_callback_info info) {
  size_t argc = 2; napi_value argv[2];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  napi_value done; napi_get_boolean(env, false, &done);
  double radius = 0;
  if (argc < 2 || napi_get_value_double(env, argv[1], &radius) != napi_ok) return done;
  if (!(radius >= 0 && radius <= 200)) return done;
  NSWindow *window = WindowOf(env, argv[0]);
  if (!window || !NSThread.isMainThread || !window.contentView) return done;
  int found = 0;
  RoundMaterials(window.contentView.superview ?: window.contentView, radius, &found);
  Round(window.contentView, radius);
  [window invalidateShadow];
  // Once the new shape has been drawn, as the shadow follows what is drawn.
  dispatch_async(dispatch_get_main_queue(), ^{ [window invalidateShadow]; });
  napi_get_boolean(env, found > 0, &done); return done;
}
// macOS decides whether a click on a panel brings its app forward as the
// panel is made. Electron makes the window first and says it is such a
// panel after, which macOS then doesn't act on, so each click brought the
// whole app forward. This says it again in the one way macOS hears late.
@interface NSWindow (OfflanePanel)
- (void)_setPreventsActivation:(BOOL)prevents;
@end
// Takes a window's native handle; whether its clicks now leave the app in
// front where it is.
static napi_value KeepInactive(napi_env env, napi_callback_info info) {
  size_t argc = 1; napi_value argv[1];
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  napi_value done; napi_get_boolean(env, false, &done);
  if (argc < 1) return done;
  NSWindow *window = WindowOf(env, argv[0]);
  if (!window || !NSThread.isMainThread || !(window.styleMask & NSWindowStyleMaskNonactivatingPanel)) return done;
  if (![window respondsToSelector:@selector(_setPreventsActivation:)]) return done;
  [window _setPreventsActivation:YES];
  napi_get_boolean(env, true, &done); return done;
}
NAPI_MODULE_INIT() {
  napi_value fn;
  napi_create_function(env, "setDark", NAPI_AUTO_LENGTH, SetDark, nullptr, &fn); napi_set_named_property(env, exports, "setDark", fn);
  napi_create_function(env, "setCorner", NAPI_AUTO_LENGTH, SetCorner, nullptr, &fn); napi_set_named_property(env, exports, "setCorner", fn);
  napi_create_function(env, "keepInactive", NAPI_AUTO_LENGTH, KeepInactive, nullptr, &fn); napi_set_named_property(env, exports, "keepInactive", fn);
  return exports;
}
