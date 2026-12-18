"""A yt-dlp JS challenge provider that runs the EJS solver in JavaScriptCore.

iOS can't start a Deno/Node/QuickJS process, so the app hands the script to
JavaScriptCore itself (the `_curated` module's `js_eval`, written in Swift).
Set `runner` to any str -> str function to use something else (the Mac test
uses a small command-line JavaScriptCore runner).
"""
from __future__ import annotations

from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
from yt_dlp.extractor.youtube.jsc.provider import (
    JsChallengeProviderError,
    register_preference,
    register_provider,
)

runner = None
try:
    import _curated  # built into the iOS app
    runner = _curated.js_eval
except ImportError:
    pass


@register_provider
class JavaScriptCoreJCP(EJSBaseJCP):
    PROVIDER_VERSION = '0.1.0'
    BUG_REPORT_LOCATION = 'Curated'
    JS_RUNTIME_NAME = 'javascriptcore'

    def is_available(self, /) -> bool:
        return runner is not None and self._available

    def _run_js_runtime(self, stdin: str, /) -> str:
        out = runner(stdin)
        if out.startswith('!'):
            raise JsChallengeProviderError(f'JavaScriptCore: {out[1:]}')
        return out


@register_preference(JavaScriptCoreJCP)
def preference(provider, requests) -> int:
    return 2000
