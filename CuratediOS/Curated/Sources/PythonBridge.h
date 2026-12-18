#ifndef PythonBridge_h
#define PythonBridge_h

/// Runs a script in JavaScriptCore and returns a malloc'd string (freed by the bridge).
typedef char *_Nonnull (*CuratedJSEval)(const char *_Nonnull code);

/// Starts Python with `home` (the bundle's python/) and `appPath` (our .py files) on sys.path, and the
/// `_curated` module (js_eval) built in. Returns NULL on success or a malloc'd error message.
char *_Nullable curated_py_start(const char *_Nonnull home, const char *_Nonnull appPath, CuratedJSEval _Nonnull jsEval);

/// Calls module.function(argument) with a str and returns its str result, malloc'd.
/// On a Python exception returns "!" followed by the traceback. Safe from any thread.
char *_Nonnull curated_py_call(const char *_Nonnull module, const char *_Nonnull function, const char *_Nonnull argument);

#endif
