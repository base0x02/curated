#include <Python/Python.h>
#include <stdlib.h>
#include <string.h>
#include "PythonBridge.h"

static CuratedJSEval js_eval_fn;

static PyObject *curated_js_eval(PyObject *self, PyObject *args) {
    const char *code;
    if (!PyArg_ParseTuple(args, "s", &code)) return NULL;
    char *copy = strdup(code);   // `code` belongs to a Python object; don't touch it without the GIL
    char *out;
    Py_BEGIN_ALLOW_THREADS
    out = js_eval_fn(copy);
    Py_END_ALLOW_THREADS
    free(copy);
    PyObject *result = PyUnicode_FromString(out);
    free(out);
    return result;
}

static PyMethodDef curated_methods[] = {
    {"js_eval", curated_js_eval, METH_VARARGS, "Run a script in JavaScriptCore; returns what it console.logs."},
    {NULL, NULL, 0, NULL},
};

static struct PyModuleDef curated_module = {PyModuleDef_HEAD_INIT, "_curated", NULL, -1, curated_methods};

static PyObject *PyInit__curated(void) { return PyModule_Create(&curated_module); }

static char *status_error(const char *what, PyStatus status, PyConfig *config) {
    PyConfig_Clear(config);
    char *message = malloc(512);
    snprintf(message, 512, "%s: %s", what, status.err_msg ? status.err_msg : "unknown");
    return message;
}

char *curated_py_start(const char *home, const char *appPath, CuratedJSEval jsEval) {
    js_eval_fn = jsEval;
    PyPreConfig preconfig;
    PyConfig config;
    PyStatus status;

    PyPreConfig_InitIsolatedConfig(&preconfig);
    preconfig.utf8_mode = 1;
    status = Py_PreInitialize(&preconfig);
    PyConfig_InitIsolatedConfig(&config);
    if (PyStatus_Exception(status)) return status_error("pre-initialize", status, &config);

    config.use_system_logger = 1;   // print() goes to the device log
    config.buffered_stdio = 0;
    config.write_bytecode = 0;      // the bundle is read-only; fetch.sh ships .pyc files
    config.install_signal_handlers = 0;

    wchar_t *wide = Py_DecodeLocale(home, NULL);
    status = PyConfig_SetString(&config, &config.home, wide);
    PyMem_RawFree(wide);
    if (PyStatus_Exception(status)) return status_error("set home", status, &config);

    status = PyConfig_Read(&config);
    if (PyStatus_Exception(status)) return status_error("read config", status, &config);

    if (PyImport_AppendInittab("_curated", PyInit__curated) == -1) {
        PyConfig_Clear(&config);
        return strdup("couldn't add the _curated module");
    }

    status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) return status_error("initialize", status, &config);

    // Our own modules go first on sys.path (set here: paths set on the config are recalculated at startup).
    PyObject *sysPath = PySys_GetObject("path");
    PyObject *app = PyUnicode_FromString(appPath);
    if (!sysPath || !app || PyList_Insert(sysPath, 0, app) != 0) {
        Py_XDECREF(app);
        return strdup("couldn't add the app folder to sys.path");
    }
    Py_DECREF(app);

    PyEval_SaveThread();   // let other threads take the GIL
    return NULL;
}

static char *exception_text(void) {
    PyObject *exc = PyErr_GetRaisedException();
    char *text = NULL;
    PyObject *tb = PyImport_ImportModule("traceback");
    if (tb && exc) {
        PyObject *lines = PyObject_CallMethod(tb, "format_exception", "O", exc);
        PyObject *empty = PyUnicode_FromString("");
        PyObject *joined = lines && empty ? PyUnicode_Join(empty, lines) : NULL;
        const char *utf8 = joined ? PyUnicode_AsUTF8(joined) : NULL;
        if (utf8) {
            text = malloc(strlen(utf8) + 2);
            text[0] = '!';
            strcpy(text + 1, utf8);
        }
        Py_XDECREF(joined); Py_XDECREF(empty); Py_XDECREF(lines);
    }
    Py_XDECREF(tb);
    Py_XDECREF(exc);
    PyErr_Clear();
    return text ? text : strdup("!unknown Python error");
}

char *curated_py_call(const char *module, const char *function, const char *argument) {
    PyGILState_STATE gil = PyGILState_Ensure();
    char *out = NULL;
    PyObject *mod = PyImport_ImportModule(module);
    PyObject *fn = mod ? PyObject_GetAttrString(mod, function) : NULL;
    PyObject *result = fn ? PyObject_CallFunction(fn, "s", argument) : NULL;
    const char *utf8 = result ? PyUnicode_AsUTF8(result) : NULL;
    out = utf8 ? strdup(utf8) : exception_text();
    Py_XDECREF(result); Py_XDECREF(fn); Py_XDECREF(mod);
    PyGILState_Release(gil);
    return out;
}
