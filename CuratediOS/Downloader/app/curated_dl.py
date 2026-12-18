"""Downloading short videos on the iPhone, for when the Mac is out of reach.

Called from Swift (`Downloader.swift`) with one JSON string and returning one: Python runs inside the app, with no
ffmpeg and no JavaScript runtime process. YouTube's JS challenge goes to JavaScriptCore (`curated_jsc`); a video that
only comes as separate video and audio is downloaded as two files, which Swift joins with AVFoundation.
"""
from __future__ import annotations

import itertools
import json
import os
import time
import traceback

import curated_jsc  # noqa: F401  registers the JavaScriptCore challenge solver
import yt_dlp

# The Mac's short-video choice: the best single file with video, H.264 first; separate streams only if there's none.
SHORT_FORMAT = 'b[vcodec!=none]/bv*+ba'
SHORT_SORT = ['lang', 'vcodec:h264', 'res', 'br']


class _Log:
    """yt-dlp's messages, kept for the app's diagnostics log; errors also returned on their own."""

    def __init__(self):
        self.lines = []
        self.start = time.time()

    def _add(self, level, msg):
        self.lines.append(f'{level} {time.time() - self.start:5.1f}s {msg}')

    def debug(self, msg):
        if not msg.startswith('[debug] '):
            self._add('D', msg)

    def info(self, msg):
        self._add('I', msg)

    def warning(self, msg):
        if 'impersonat' not in msg and 'DASH m4a' not in msg:
            self._add('W', msg)

    def error(self, msg):
        self._add('E', msg)


def _options(log, cache_dir, **extra):
    return {
        'logger': log,
        'noprogress': True,
        'js_runtimes': {},  # no Deno/Node/Bun/QuickJS: JavaScriptCore only
        'cachedir': cache_dir,
        'retries': 3,
        'socket_timeout': 20,
        **extra,
    }


def _error_text(e):
    text = str(e)
    for prefix in ('ERROR: ',):
        if text.startswith(prefix):
            text = text[len(prefix):]
    return text.strip()


def list_tiktok(job_json: str) -> str:
    """A TikTok creator's newest posts, newest first, until `stopBefore` (a Unix time) is passed by a few posts or
    `max` are listed. {"handle", "stopBefore", "max", "cacheDir"} -> {"entries": [{id, timestamp, views, title}], "error"?}
    """
    job = json.loads(job_json)
    log = _Log()
    entries, error = [], None
    stop_before = job.get('stopBefore') or 0
    old_streak = 0
    try:
        opts = _options(log, job['cacheDir'], extract_flat='in_playlist', lazy_playlist=True)
        with yt_dlp.YoutubeDL(opts) as ydl:
            info = ydl.extract_info(f"https://www.tiktok.com/@{job['handle']}", download=False, process=False)
            for entry in itertools.islice(info.get('entries') or [], job.get('max', 30)):
                timestamp = entry.get('timestamp')
                entries.append({'id': str(entry.get('id')), 'timestamp': timestamp,
                                'views': entry.get('view_count'), 'title': entry.get('title')})
                # Up to 3 pinned posts come first, so stop only after a few older ones in a row.
                old_streak = old_streak + 1 if (timestamp or 0) < stop_before else 0
                if old_streak >= 4:
                    break
    except Exception as e:  # noqa: BLE001
        error = _error_text(e)
    return json.dumps({'entries': entries, 'error': error, 'log': log.lines[-20:]})


def download(job_json: str) -> str:
    """One video into `outdir` as `name`.<ext>: {"url", "outdir", "name", "cacheDir"} ->
    {"ok", "files": [{path, vcodec, acodec}], "info": {id, title, description, timestamp, duration, view_count},
    "error"?, "log"}. Two files (video, then audio) when the video only comes as separate streams.
    """
    job = json.loads(job_json)
    log = _Log()
    result = {'ok': False, 'files': []}
    try:
        opts = _options(log, job['cacheDir'], format=SHORT_FORMAT, format_sort=SHORT_SORT,
                        outtmpl=os.path.join(job['outdir'], job['name'] + '.%(format_id)s.%(ext)s'),
                        overwrites=True)
        with yt_dlp.YoutubeDL(opts) as ydl:
            # Looked up once; each stream is then downloaded on its own (no ffmpeg to merge them).
            info = ydl.extract_info(job['url'], download=False)
            if info.get('_type', 'video') != 'video':
                raise ValueError('Not a single video')
            for fmt in info.get('requested_formats') or [info]:
                one = {k: v for k, v in info.items() if k not in ('requested_formats', 'requested_downloads')}
                one.update(fmt)
                ydl.process_info(one)
                path = one.get('filepath')
                if not path or not os.path.exists(path):
                    raise ValueError(f"Format {fmt.get('format_id')} didn't download")
                result['files'].append({'path': path, 'vcodec': fmt.get('vcodec'), 'acodec': fmt.get('acodec')})
            result['info'] = {key: info.get(key) for key in
                              ('id', 'title', 'description', 'timestamp', 'duration', 'view_count')}
            result['ok'] = True
    except Exception as e:  # noqa: BLE001
        result['error'] = _error_text(e)
        if not isinstance(e, yt_dlp.utils.DownloadError):
            log.lines.append(traceback.format_exc())
    result['log'] = log.lines[-30:]
    return json.dumps(result)


def versions(_: str = '') -> str:
    import sys

    import yt_dlp_ejs
    from yt_dlp.version import __version__
    return json.dumps({'python': sys.version.split()[0], 'yt_dlp': __version__, 'ejs': yt_dlp_ejs.version})
