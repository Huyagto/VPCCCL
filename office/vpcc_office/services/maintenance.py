"""Bounded diagnostic retention; operational history is never a cleanup target."""
from __future__ import annotations

from dataclasses import dataclass, replace
import json
import os
from pathlib import Path
import re
import stat
import threading
import time

DAY = 86400
LOG_LIMIT = 200 * 1024**2
TEST_LIMIT = 512 * 1024**2


@dataclass(frozen=True)
class Candidate:
    path: Path
    root: Path
    size: int
    mtime_ns: int
    ctime_ns: int
    activity: float
    group: str


def _reparse(path):
    info = path.lstat()
    return stat.S_ISLNK(info.st_mode) or bool(getattr(info, "st_file_attributes", 0) & 0x400)


def _safe(path, root):
    try:
        path.relative_to(root)
        current = path
        while True:
            if _reparse(current):
                return False
            if current == root:
                return True
            current = current.parent
    except (OSError, ValueError):
        return False


def _files(folder, group, recursive=False):
    if not folder.is_dir() or _reparse(folder):
        return
    stack = [folder]
    while stack:
        parent = stack.pop()
        try:
            with os.scandir(parent) as entries:
                for entry in entries:
                    try:
                        path = Path(entry.path)
                        if _reparse(path):
                            continue
                        if entry.is_dir(follow_symlinks=False):
                            if recursive:
                                stack.append(path)
                            continue
                        if not entry.is_file(follow_symlinks=False):
                            continue
                        if group == "logs" and (path.suffix.lower() not in {".log", ".txt", ".jsonl"} or
                                                not path.name.startswith(("run-", "launcher-", "session-", "chromedriver"))):
                            continue
                        info = entry.stat(follow_symlinks=False)
                        yield Candidate(path, folder, info.st_size, info.st_mtime_ns, info.st_ctime_ns,
                                        max(info.st_mtime, info.st_ctime), group)
                    except OSError:
                        continue
        except OSError:
            continue


def _evict(files, days, limit, now):
    total = sum(item.size for item in files)
    selected = []
    for item in sorted(files, key=lambda entry: entry.activity):
        # Protect recent activity even when a group is over its size budget.
        if now-item.activity < 2*DAY:
            continue
        if now-item.activity > days*DAY or total > limit:
            selected.append(item)
            total -= item.size
    return selected


def collect_plan(project, include_tests=False, now=None):
    project = Path(project).absolute()
    now = time.time() if now is None else now
    folders = [project/"logs", project/"CENMAudit"/"logs", project/"CENMScan-backup"/"logs"]
    scan = project/"CENMScan-backup"
    if scan.is_dir() and _safe(scan, project):
        folders.extend(path/"logs" for path in scan.iterdir()
                       if re.fullmatch(r"queue-[0-9a-f]{32}", path.name))
    logs = []
    for folder in folders:
        if _safe(folder, project):
            logs.extend(replace(item, root=project) for item in _files(folder, "logs"))
    tests = []
    if include_tests:
        for folder in (project/"tests"/"results", project/"tests"/"browser-results"):
            if _safe(folder, project):
                tests.extend(replace(item, root=project) for item in _files(folder, "tests", recursive=True))
    selected = _evict(logs, 30, LOG_LIMIT, now) + _evict(tests, 14, TEST_LIMIT, now)
    return {"candidates": selected, "log_bytes": sum(p.size for p in logs),
            "test_bytes": sum(p.size for p in tests), "files": len(logs)+len(tests),
            "cleanup_bytes": sum(p.size for p in selected)}


def apply_plan(plan):
    removed, saved, skipped = 0, 0, 0
    for item in plan["candidates"]:
        try:
            if not _safe(item.path, item.root):
                skipped += 1
                continue
            info = item.path.stat()
            if (info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (item.size, item.mtime_ns, item.ctime_ns):
                skipped += 1
                continue
            item.path.unlink()
            removed += 1
            saved += item.size
        except OSError:
            skipped += 1
    return {"removed": removed, "saved": saved, "skipped": skipped}


def start_daily_cleanup(project, data):
    """One background pass per day for log files only; never sweep test results automatically."""
    marker = Path(data)/"maintenance-last.json"
    def work():
        try:
            now = time.time()
            if marker.exists() and now-marker.stat().st_mtime < DAY:
                return
            result = apply_plan(collect_plan(project, now=now))
            result["time"] = now
            temporary = marker.with_suffix(".tmp")
            temporary.write_text(json.dumps(result), encoding="utf-8")
            os.replace(temporary, marker)
        except OSError:
            # Retention must not stop users opening the app; locked files wait for the next pass.
            pass
    threading.Thread(target=work, name="vpcc-log-retention", daemon=True).start()
