// Gives one window macOS's dark appearance while the rest of the app stays
// light. Electron can only set that for the whole app (nativeTheme).
// Build it with `npm run build:window-appearance`; the result,
// window_appearance.node, is committed beside this file.
#import <AppKit/AppKit.h>
#include <node_api.h>
static napi_value SetDark(napi_env env, napi_callback_info info) {
  // The window's native handle: a Buffer holding its NSView pointer.
  size_t argc = 1; napi_value argv[1]; void *data = nullptr; size_t length = 0; bool isBuffer = false;
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  napi_value done; napi_get_boolean(env, false, &done);
  if (argc < 1 || napi_is_buffer(env, argv[0], &isBuffer) != napi_ok || !isBuffer) return done;
  if (napi_get_buffer_info(env, argv[0], &data, &length) != napi_ok || length != sizeof(void *)) return done;
  NSView *view = (__bridge NSView *)*reinterpret_cast<void **>(data);
  NSWindow *window = view.window;
  if (!window || !NSThread.isMainThread) return done;
  window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
  napi_get_boolean(env, true, &done); return done;
}
NAPI_MODULE_INIT() { napi_value fn; napi_create_function(env, "setDark", NAPI_AUTO_LENGTH, SetDark, nullptr, &fn); napi_set_named_property(env, exports, "setDark", fn); return exports; }
